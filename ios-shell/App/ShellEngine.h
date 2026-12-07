// Objective-C <-> Swift bridge for the CastNX iOS 26+ shared shell.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Initializes shell logging (Documents/shell-log.txt), writes Documents/shell-features.txt,
/// logs available free disk space, and enables per-layer Metal HUD control before any Metal device exists.
void castnx_shell_init(void);

/// Returns the Documents directory path for CastNX Shell.
const char *castnx_shell_documents_dir(void);

/// Returns DM_SHELL_PLAY title ID if passed at launch (e.g. via devicectl process launch), else NULL.
const char *castnx_shell_auto_play_title_id(void);

/// Validates a romfs.img file: returns 1 if valid DMROMFS1 without trailer, 2 if valid DMROMFS1 + DMMSLTR1 trailer, 0 if invalid.
/// When returning 2, writes chainOut (if non-NULL, capacity >= 32), romfsBytesOut, and mslBytesOut.
int castnx_shell_check_romfs_trailer(
    const char *path,
    uint64_t *romfsBytesOut,
    uint64_t *mslBytesOut,
    char *chainOut,
    int chainCap
);

/// Launches an embedded game framework inside the current shell window.
/// Returns NULL on success, or an error string on failure.
const char *castnx_shell_launch_game(
    const char *titleID,
    const char *frameworkDir,
    const char *frameworkExecutable,
    const char *imageMarker,
    const char *romfsPath,
    const char *aocPath,
    const char *language,
    int showFPS,
    int metalHUD,
    const char *extraEnvJSON,
    void *window
);

/// Forwards UIWindowScene lifecycle focus events (0=resign, 1=bg, 2=fg, 3=active) to the running game.
void castnx_shell_focus_event(int ev);

/// Returns 1 while a game framework has taken over the window.
int castnx_shell_game_running(void);

/// Returns available device storage in bytes (or 0 if unavailable).
uint64_t castnx_shell_free_disk_bytes(void);

#ifdef __cplusplus
}
#endif
