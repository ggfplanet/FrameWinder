#include "framewinder_bridge_internal.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <fuji.h>
#include <fujiptp.h>

int fuji_capture(struct PtpRuntime *r);

/* ---------- Non-blocking Port 55741 Async Event Socket Helpers ---------- */

static int read_exact_event_bytes(struct PtpRuntime *r, uint8_t *dst, uint32_t expected, int max_wait_ms) {
    uint32_t offset = 0;
    int waited_ms = 0;
    while (offset < expected) {
        errno = 0;
        int n = ptpip_event_read(r, dst + offset, expected - offset);
        if (n < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK) {
                if (waited_ms >= max_wait_ms) {
                    return (offset == 0) ? 0 : PTP_IO_ERR;
                }
                usleep(10 * 1000);
                waited_ms += 10;
                continue;
            }
            return n;
        }
        if (n == 0) {
            return (offset == 0) ? 0 : PTP_IO_ERR;
        }
        offset += (uint32_t)n;
        waited_ms = 0;
    }
    return (int)offset;
}

static int drain_event_packets(
    struct PtpRuntime *r,
    int max_wait_first_ms,
    int max_wait_next_ms,
    int max_packets
) {
    if (r == NULL || r->priv == NULL || !r->priv->opened_liveview_sockets) {
        return 0;
    }

    int count = 0;
    for (int i = 0; i < max_packets; i++) {
        uint8_t len_buf[4];
        int wait_ms = (i == 0) ? max_wait_first_ms : max_wait_next_ms;
        int got = read_exact_event_bytes(r, len_buf, sizeof(len_buf), wait_ms);
        if (got != (int)sizeof(len_buf)) {
            break;
        }

        uint32_t pkt_len = 0;
        ptp_read_u32(len_buf, &pkt_len);
        if (pkt_len < 4 || pkt_len > 65536) {
            break;
        }

        uint32_t remaining = pkt_len - 4;
        uint8_t scratch[256];
        while (remaining > 0) {
            uint32_t chunk = (remaining > sizeof(scratch)) ? (uint32_t)sizeof(scratch) : remaining;
            int body_got = read_exact_event_bytes(r, scratch, chunk, 250);
            if (body_got <= 0) {
                return count;
            }
            remaining -= (uint32_t)body_got;
        }
        count++;
    }
    return count;
}

/* ---------- Photo Capture, Movie Recording & Autofocus (S1 Lock) ---------- */

int32_t fw_bridge_capture_photo(FWBridgeSession *session) {
    if (session == NULL || session->runtime == NULL || !session->connected) {
        return PTP_RUNTIME_ERR;
    }

    struct PtpRuntime *r = session->runtime;
    session->last_error[0] = '\0';

    /* Clear any stale async packets before triggering a new shutter sequence. */
    (void)drain_event_packets(r, 0, 0, 8);

    int rc = fuji_capture(r);
    if (rc != 0) {
        snprintf(
            session->last_error,
            sizeof(session->last_error),
            "Foto-Ausloesung fehlgeschlagen (rc=%d, Ret=0x%X)",
            rc,
            ptp_get_return_code(r)
        );
        (void)fw_bridge_poll_events_extended(session);
        return rc;
    }

    /* Fujifilm bodies emit async events on port 55741 and hold Live-View in post-capture preview
       until the host calls GetCapturePreview (0x9022) and drains the trailing async event. */
    int ev_before = drain_event_packets(r, 4000, 350, 2);

    int preview_rc = PTP_OK;
    for (int attempt = 0; attempt < 10; attempt++) {
        struct PtpCommand preview_cmd;
        memset(&preview_cmd, 0, sizeof(preview_cmd));
        preview_cmd.code = PTP_OC_FUJI_GetCapturePreview;
        preview_cmd.param_length = 0;

        preview_rc = ptp_send(r, &preview_cmd);
        if (preview_rc == PTP_OK) {
            break;
        }
        if (preview_rc == PTP_CHECK_CODE) {
            usleep(150 * 1000);
            (void)drain_event_packets(r, 50, 50, 2);
            continue;
        }
        if (preview_rc == PTP_IO_ERR || preview_rc == PTP_CLOSED) {
            snprintf(
                session->last_error,
                sizeof(session->last_error),
                "Post-Capture-Vorschau fehlgeschlagen (rc=%d)",
                preview_rc
            );
            return preview_rc;
        }
        break;
    }

    ptp_verbose_log(
        r,
        "Capture complete: ev_before=%d, GetCapturePreview(0x9022) rc=%d ret=0x%X\n",
        ev_before,
        preview_rc,
        ptp_get_return_code(r)
    );

    (void)drain_event_packets(r, 600, 150, 2);
    session->focus_locked = false;
    (void)fw_bridge_poll_events_extended(session);
    return PTP_OK;
}

int32_t fw_bridge_autofocus(FWBridgeSession *session, uint8_t grid_x, uint8_t grid_y) {
    if (session == NULL || session->runtime == NULL || !session->connected) {
        return PTP_RUNTIME_ERR;
    }

    struct PtpRuntime *r = session->runtime;
    session->last_error[0] = '\0';

    uint32_t upper = (session->focus_point_raw & 0xFFFF0000U);
    if (upper == 0) {
        upper = 0x03020000U;
    }

    uint32_t param = 0;
    if (grid_x == 0 || grid_y == 0) {
        param = (session->focus_point_raw != 0) ? session->focus_point_raw : 0x03020705U;
    } else {
        param = upper | ((uint32_t)grid_x << 8) | (uint32_t)grid_y;
    }

    struct PtpCommand cmd;
    memset(&cmd, 0, sizeof(cmd));
    cmd.code = PTP_OC_FUJI_LockS1Lock;
    cmd.param_length = 1;
    cmd.params[0] = param;

    int rc = ptp_send(r, &cmd);
    if (rc == PTP_CHECK_CODE && grid_x == 0 && grid_y == 0) {
        memset(&cmd, 0, sizeof(cmd));
        cmd.code = PTP_OC_FUJI_LockS1Lock;
        cmd.param_length = 0;
        rc = ptp_send(r, &cmd);
    }

    if (rc != 0) {
        snprintf(
            session->last_error,
            sizeof(session->last_error),
            "Autofokus fehlgeschlagen (rc=%d, Ret=0x%X)",
            rc,
            ptp_get_return_code(r)
        );
        return rc;
    }

    (void)drain_event_packets(r, 150, 50, 1);
    session->focus_locked = true;
    (void)fw_bridge_poll_events_extended(session);
    return PTP_OK;
}

int32_t fw_bridge_unlock_focus(FWBridgeSession *session) {
    if (session == NULL || session->runtime == NULL || !session->connected) {
        return PTP_RUNTIME_ERR;
    }

    struct PtpRuntime *r = session->runtime;
    session->last_error[0] = '\0';

    struct PtpCommand cmd;
    memset(&cmd, 0, sizeof(cmd));
    cmd.code = PTP_OC_FUJI_UnlockS1Lock;
    cmd.param_length = 0;

    int rc = ptp_send(r, &cmd);
    if (rc != 0 && rc != PTP_CHECK_CODE) {
        snprintf(
            session->last_error,
            sizeof(session->last_error),
            "Fokus-Freigabe fehlgeschlagen (rc=%d, Ret=0x%X)",
            rc,
            ptp_get_return_code(r)
        );
        return rc;
    }

    session->focus_locked = false;
    (void)drain_event_packets(r, 100, 50, 1);
    (void)fw_bridge_poll_events_extended(session);
    return PTP_OK;
}

int32_t fw_bridge_set_movie_recording(FWBridgeSession *session, bool start) {
    if (session == NULL || session->runtime == NULL || !session->connected) {
        return PTP_RUNTIME_ERR;
    }
    struct PtpCommand cmd;
    memset(&cmd, 0, sizeof(cmd));
    cmd.code = start ? PTP_OC_FUJI_InitiateMovieCapture : PTP_OC_FUJI_TerminateMovieCapture;
    cmd.param_length = 0;

    int rc = ptp_send(session->runtime, &cmd);
    if (rc != 0) {
        snprintf(
            session->last_error,
            sizeof(session->last_error),
            "Video-%s fehlgeschlagen (rc=%d, Ret=0x%X)",
            start ? "Start" : "Stopp",
            rc,
            ptp_get_return_code(session->runtime)
        );
        return rc;
    }
    (void)fw_bridge_poll_events_extended(session);
    return PTP_OK;
}
