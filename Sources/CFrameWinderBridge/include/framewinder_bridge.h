#ifndef FRAMEWINDER_BRIDGE_H
#define FRAMEWINDER_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Opaque session handle wrapping libfuji / libpict runtime state.
typedef struct FWBridgeSession FWBridgeSession;

/// Fujifilm Wi-Fi protocol variant to use during setup.
typedef enum {
    /// Manual Wi-Fi / legacy "Wireless Communication" / Camera Remote flow.
    FW_BRIDGE_MODE_WIRELESS_COMM = 0,
    /// Modern Fujifilm XApp flow (typically after Bluetooth Wi-Fi handover).
    FW_BRIDGE_MODE_XAPP = 1
} FWBridgeMode;

/// Log severity emitted by the C bridge.
typedef enum {
    FW_LOG_VERBOSE = 0,
    FW_LOG_INFO = 1,
    FW_LOG_ERROR = 2
} FWBridgeLogLevel;

/// Callback for routing C-level protocol logs back into Swift.
typedef void (*FWBridgeLogCallback)(
    void *user_ctx,
    FWBridgeLogLevel level,
    const char *message
);

/// Callback invoked for each downloaded chunk of an object.
/// Return 0 to continue, non-zero to cancel.
typedef int (*FWBridgeChunkCallback)(
    void *user_ctx,
    const uint8_t *bytes,
    uint32_t length,
    uint32_t offset,
    uint32_t total_size
);

/// Information about a single SD card slot reported by the camera.
typedef struct {
    int32_t card_id;
    char name[64];
    uint32_t object_count;
} FWBridgeCardInfo;

/// Diagnostic summary collected immediately after connecting to the camera.
typedef struct {
    char camera_name[64];
    int32_t camera_state;
    int32_t remote_version;
    int32_t remote_image_view_version;
    int32_t remote_image_view_ex_version;
    int32_t active_card_id;
    int32_t total_object_count;
    bool has_explicit_handle_list;
    FWBridgeMode effective_mode;
    FWBridgeCardInfo cards[2];
    uint32_t card_count;
} FWBridgeSessionInfo;

/// Metadata for a single image/file stored on the camera SD card.
typedef struct {
    uint32_t handle;
    uint32_t storage_id;
    uint16_t object_format;
    uint32_t compressed_size;
    uint32_t image_width;
    uint32_t image_height;
    char filename[64];
    char date_created[32];
} FWBridgeObjectInfo;

/// Allocates a new bridge session. Must be destroyed with `fw_bridge_destroy`.
FWBridgeSession *fw_bridge_create(
    bool verbose,
    FWBridgeLogCallback log_cb,
    void *log_ctx
);

/// Disconnects (if connected) and frees all session resources.
void fw_bridge_destroy(FWBridgeSession *session);

/// Optionally binds outgoing TCP sockets to a specific BSD interface (e.g. "en0")
/// via IP_BOUND_IF on macOS/iOS so traffic stays on the camera Wi-Fi hotspot.
void fw_bridge_set_interface(FWBridgeSession *session, const char *interface_name);

/// Requests cancellation of an in-progress transfer or setup step.
void fw_bridge_request_cancel(FWBridgeSession *session, bool cancel);

/// Connects over TCP to the camera and executes the Fujifilm PTP/IP setup sequence.
/// Returns 0 on success or a negative PtpRuntimeError code on failure.
int32_t fw_bridge_connect(
    FWBridgeSession *session,
    const char *ip_address,
    int32_t port,
    FWBridgeMode mode,
    const char *client_name,
    FWBridgeSessionInfo *out_info
);

/// Cleanly closes the PTP session and TCP sockets.
void fw_bridge_disconnect(FWBridgeSession *session);

/// Returns the number of accessible objects on the currently active card.
int32_t fw_bridge_get_object_count(FWBridgeSession *session);

/// Resolves a 0-based index into a Fujifilm PTP object handle (returns -1 if out of range).
int32_t fw_bridge_get_handle_at(FWBridgeSession *session, int32_t index);

/// Fetches metadata (filename, resolution, size, date) for a specific object handle.
int32_t fw_bridge_get_object_info(
    FWBridgeSession *session,
    uint32_t handle,
    FWBridgeObjectInfo *out_info
);

/// Fetches the JPEG thumbnail for an object handle.
/// On success, `*out_data` points to a heap buffer that must be freed via `fw_bridge_free_buffer`.
int32_t fw_bridge_get_thumbnail(
    FWBridgeSession *session,
    uint32_t handle,
    uint8_t **out_data,
    uint32_t *out_length
);

/// Downloads an object in chunks using Fujifilm's GetPartialObject protocol.
/// Set `compress_for_smartphone` to false for full-resolution JPEGs.
int32_t fw_bridge_download_object(
    FWBridgeSession *session,
    uint32_t handle,
    bool compress_for_smartphone,
    FWBridgeObjectInfo *out_info,
    FWBridgeChunkCallback chunk_cb,
    void *user_ctx
);

/// Switches active SD card slot (e.g., 1 or 2 on dual-slot bodies like the X-T4).
int32_t fw_bridge_switch_card(
    FWBridgeSession *session,
    int32_t card_id,
    FWBridgeSessionInfo *out_info
);

/* ---------- Wi-Fi Live-View & Camera Controls ---------- */

/// Exposure step direction target for Fujifilm step opcodes (0x902C..0x902E).
typedef enum {
    FW_BRIDGE_STEP_SHUTTER = 0,
    FW_BRIDGE_STEP_FNUMBER = 1,
    FW_BRIDGE_STEP_EXPOSURE_BIAS = 2
} FWBridgeStepKind;

/// Live exposure & camera status parsed from PTP_DPC_FUJI_EventsList_D212.
typedef struct {
    uint32_t iso;
    uint32_t fnumber;
    uint32_t shutter_speed;
    uint32_t film_simulation;
    int32_t exposure_bias;
    bool has_exposure_bias;
    uint32_t white_balance;
    uint32_t battery_level;
    uint32_t shots_remaining;
    uint32_t movie_remaining_sec;
    bool liveview_active;
    bool focus_locked;
    uint32_t focus_point_raw;
    bool has_movie_available;
    bool movie_available;
} FWBridgeLiveViewStatus;

/// Switches the active Wi-Fi session into Live-View mode and opens event/video sockets.
int32_t fw_bridge_enter_liveview(FWBridgeSession *session);

/// Exits Live-View mode cleanly and switches back to the image gallery without dropping Wi-Fi.
int32_t fw_bridge_exit_liveview(
    FWBridgeSession *session,
    FWBridgeSessionInfo *out_info
);

/// Reads the next MJPEG Live-View JPEG frame from TCP port 55742 (non-blocking check on header).
/// If no frame is ready yet, returns 0 with `*out_data = NULL` and `*out_length = 0`.
/// Otherwise `*out_data` must be freed via `fw_bridge_free_buffer`.
int32_t fw_bridge_read_liveview_frame(
    FWBridgeSession *session,
    uint8_t **out_data,
    uint32_t *out_length
);

/// Polls camera events (0xD212) and returns current ISO, aperture, shutter, film sim, etc.
int32_t fw_bridge_get_liveview_status(
    FWBridgeSession *session,
    FWBridgeLiveViewStatus *out_status
);

/// Triggers a still photo capture over Wi-Fi (PTP_OC_InitiateCapture) and clears post-capture preview state.
int32_t fw_bridge_capture_photo(FWBridgeSession *session);

/// Locks S1 autofocus at the current focus point (grid_x == 0 || grid_y == 0) or Touch-AF coordinates (0x9026).
int32_t fw_bridge_autofocus(FWBridgeSession *session, uint8_t grid_x, uint8_t grid_y);

/// Unlocks S1 autofocus/exposure lock (0x9027).
int32_t fw_bridge_unlock_focus(FWBridgeSession *session);

/// Starts (`start == true`) or stops (`start == false`) movie recording over Wi-Fi (0x9020/0x9021).
int32_t fw_bridge_set_movie_recording(FWBridgeSession *session, bool start);

/// Steps shutter speed, aperture, or exposure bias up/down by one increment.
int32_t fw_bridge_step_control(
    FWBridgeSession *session,
    FWBridgeStepKind kind,
    bool step_up
);

/// Copies the camera's supported raw values for a property (from GetPropertyDescriptors 0x902B).
int32_t fw_bridge_get_prop_options(
    FWBridgeSession *session,
    uint16_t prop_code,
    uint32_t *out_values,
    uint32_t max_count,
    uint32_t *out_count
);

/// Sets a 16-bit PTP device property (e.g. FilmSimulation 0xD001, WhiteBalance 0x5005).
int32_t fw_bridge_set_prop_u16(
    FWBridgeSession *session,
    uint16_t prop_code,
    uint16_t value
);

/// Sets a 32-bit PTP device property (e.g. ExposureIndex / ISO 0xD02A).
int32_t fw_bridge_set_prop_u32(
    FWBridgeSession *session,
    uint16_t prop_code,
    uint32_t value
);

/// Applies a camera-side XApp star rating bitmask filter (0xD603) and reloads filtered handles (0xD621).
/// Bit 0 = 0 stars .. Bit 5 = 5 stars; 0x3F = all photos.
int32_t fw_bridge_apply_star_filter(
    FWBridgeSession *session,
    uint16_t star_bitmask,
    FWBridgeSessionInfo *out_info
);

/// Copies the last error message recorded on this session into `buffer`.
void fw_bridge_get_last_error(
    FWBridgeSession *session,
    char *buffer,
    size_t buffer_size
);

/// Frees a heap buffer returned by `fw_bridge_get_thumbnail`.
void fw_bridge_free_buffer(uint8_t *buffer);

/// Returns a human-readable description for a libpict/libfuji status code.
const char *fw_bridge_error_string(int32_t code);

#ifdef __cplusplus
}
#endif

#endif /* FRAMEWINDER_BRIDGE_H */
