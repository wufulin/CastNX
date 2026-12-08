// CastNX iOS 26+ Shared Shell runtime loader and RomFS/trailer validator.
// MIT License — adapted from LNPANDY/NX2Apple frontend-ios/Shell/ShellMain.m.
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "ShellEngine.h"
#include "ShellGlue.h"

#define CASTNX_ROMFS_MAGIC "DMROMFS1"
#define CASTNX_MSL_MAGIC   "DMMSLTR1"
#define CASTNX_MSL_ALIGN   16384ull

typedef struct __attribute__((packed)) {
    char     magic[8];
    uint32_t version;
    uint8_t  gfx_api;
    uint8_t  flags;
    uint16_t chain_len;
    uint64_t base_romfs_size;
    uint64_t msl_offset;
    uint64_t msl_size;
    char     chain[24];
} castnx_msl_footer_t;
_Static_assert(sizeof(castnx_msl_footer_t) == 64, "DMMSLTR1 footer must be 64 bytes");

static dm_glue_focus_fn g_focus_fn = NULL;
static int g_game_running = 0;
static char g_docs_buf[PATH_MAX];
static char g_last_err[512];

static const char *set_err(NSString *msg) {
    snprintf(g_last_err, sizeof g_last_err, "%s", msg.UTF8String ?: "Unknown shell error");
    fprintf(stderr, "[RED] shell: %s\n", g_last_err);
    return g_last_err;
}

static NSString *documents_path(void) {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
}

static void exclude_from_backup(NSString *path) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:path]) return;
    NSURL *u = [NSURL fileURLWithPath:path];
    [u setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
}

static void apply_env_file(NSString *path) {
    NSString *txt = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!txt.length) return;
    for (NSString *raw in [txt componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *ln = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!ln.length || [ln hasPrefix:@"#"]) continue;
        NSRange eq = [ln rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) continue;
        NSString *k = [[ln substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *v = [ln substringFromIndex:eq.location + 1];
        if (k.length && !getenv(k.UTF8String)) {
            setenv(k.UTF8String, v.UTF8String, 0);
            fprintf(stderr, "shell: env %s=%s (%s)\n", k.UTF8String, v.UTF8String, path.lastPathComponent.UTF8String);
        }
    }
}

uint64_t castnx_shell_free_disk_bytes(void) {
    NSURL *u = [NSURL fileURLWithPath:documents_path()];
    NSDictionary *vals = [u resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey, NSURLVolumeAvailableCapacityKey] error:nil];
    NSNumber *imp = vals[NSURLVolumeAvailableCapacityForImportantUsageKey];
    if (imp && imp.longLongValue > 0) return (uint64_t)imp.longLongValue;
    NSNumber *avail = vals[NSURLVolumeAvailableCapacityKey];
    return (avail && avail.longLongValue > 0) ? (uint64_t)avail.longLongValue : 0;
}

void castnx_shell_init(void) {
    static int once = 0;
    if (once++) return;

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *doc = documents_path();
    snprintf(g_docs_buf, sizeof g_docs_buf, "%s", doc.fileSystemRepresentation);

    NSString *gamesDir = [doc stringByAppendingPathComponent:@"games"];
    [fm createDirectoryAtPath:gamesDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *logPath = [doc stringByAppendingPathComponent:@"shell-log.txt"];
    NSString *prevPath = [doc stringByAppendingPathComponent:@"shell-log.prev.txt"];
    [fm removeItemAtPath:prevPath error:nil];
    [fm moveItemAtPath:logPath toPath:prevPath error:nil];
    if (freopen(logPath.fileSystemRepresentation, "w", stderr)) {
        setvbuf(stderr, NULL, _IOLBF, 0);
    }

    // Enable per-layer Metal Performance HUD toggling before any MTLDevice is created.
    if (!getenv("MTL_HUD_ENABLED")) setenv("MTL_HUD_ENABLED", "1", 0);
    setenv("DM_HUD_PER_LAYER", "1", 1);

    // Advertise supported shell protocol features to CastNX Mac companion.
    NSString *features = @"castnx-shell-v1\nmsl-trailer-v1\nparts-v1\n";
    [features writeToFile:[doc stringByAppendingPathComponent:@"shell-features.txt"]
               atomically:YES
                 encoding:NSUTF8StringEncoding
                    error:nil];

    uint64_t freeBytes = castnx_shell_free_disk_bytes();
    UIDevice *dev = UIDevice.currentDevice;
    fprintf(stderr, "shell: CastNX iOS Shell started (%s, %s %s)\n",
            dev.model.UTF8String ?: "iOS",
            dev.systemName.UTF8String ?: "iOS",
            dev.systemVersion.UTF8String ?: "?");
    fprintf(stderr, "shell: free space %llu bytes\n", (unsigned long long)freeBytes);
}

const char *castnx_shell_documents_dir(void) {
    if (!g_docs_buf[0]) castnx_shell_init();
    return g_docs_buf;
}

const char *castnx_shell_auto_play_title_id(void) {
    const char *v = getenv("DM_SHELL_PLAY");
    return (v && strlen(v) == 16) ? v : NULL;
}

static int pread_exact(int fd, void *buf, size_t n, off_t off) {
    size_t got = 0;
    while (got < n) {
        ssize_t r = pread(fd, (char *)buf + got, n - got, off + (off_t)got);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return 0;
        got += (size_t)r;
    }
    return 1;
}

int castnx_shell_check_romfs_trailer(
    const char *path,
    uint64_t *romfsBytesOut,
    uint64_t *mslBytesOut,
    char *chainOut,
    int chainCap
) {
    if (romfsBytesOut) *romfsBytesOut = 0;
    if (mslBytesOut) *mslBytesOut = 0;
    if (chainOut && chainCap > 0) chainOut[0] = '\0';
    if (!path || !*path) return 0;

    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;

    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size < 32) {
        close(fd);
        return 0;
    }
    uint64_t fileSize = (uint64_t)st.st_size;

    uint8_t hdr[32];
    if (!pread_exact(fd, hdr, sizeof hdr, 0) || memcmp(hdr, CASTNX_ROMFS_MAGIC, 8) != 0) {
        close(fd);
        return 0;
    }
    uint64_t ioff = 0, isz = 0;
    memcpy(&ioff, hdr + 8, 8);
    memcpy(&isz, hdr + 16, 8);
    if (ioff < 32ull || ioff > fileSize || isz > fileSize - ioff) {
        close(fd);
        return 0;
    }
    uint64_t baseEnd = ioff + isz;
    if (romfsBytesOut) *romfsBytesOut = baseEnd;

    if (fileSize == baseEnd) {
        close(fd);
        return 1;
    }
    if (fileSize - baseEnd < sizeof(castnx_msl_footer_t)) {
        close(fd);
        return 0;
    }

    castnx_msl_footer_t f;
    uint64_t footerOff = fileSize - sizeof(castnx_msl_footer_t);
    if (!pread_exact(fd, &f, sizeof f, (off_t)footerOff)) {
        close(fd);
        return 0;
    }
    uint64_t expectedOff = (baseEnd + (CASTNX_MSL_ALIGN - 1ull)) & ~(CASTNX_MSL_ALIGN - 1ull);
    if (memcmp(f.magic, CASTNX_MSL_MAGIC, 8) != 0 ||
        f.version != 1u ||
        f.gfx_api < 1u || f.gfx_api > 3u ||
        f.base_romfs_size != baseEnd ||
        f.msl_offset != expectedOff ||
        f.msl_size < 32ull ||
        f.msl_offset > footerOff ||
        f.msl_size > footerOff - f.msl_offset) {
        close(fd);
        return 0;
    }

    // Verify embedded DMROMFS1 shader sub-image magic
    char mslMagic[8];
    if (!pread_exact(fd, mslMagic, 8, (off_t)f.msl_offset) || memcmp(mslMagic, CASTNX_ROMFS_MAGIC, 8) != 0) {
        close(fd);
        return 0;
    }
    close(fd);

    if (mslBytesOut) *mslBytesOut = f.msl_size;
    if (chainOut && chainCap > 0) {
        size_t clen = f.chain_len < sizeof(f.chain) ? f.chain_len : sizeof(f.chain);
        if (clen >= (size_t)chainCap) clen = (size_t)chainCap - 1;
        memcpy(chainOut, f.chain, clen);
        chainOut[clen] = '\0';
    }
    return 2;
}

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
) {
    if (g_game_running) return set_err(@"A game is already running in this session.");
    if (!titleID || !frameworkDir || !frameworkExecutable || !romfsPath || !window) {
        return set_err(@"Incomplete launch arguments.");
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *tid = @(titleID).uppercaseString;
    NSString *fwDir = @(frameworkDir);
    NSString *fwExeName = @(frameworkExecutable);
    NSString *markerName = (imageMarker && *imageMarker) ? @(imageMarker) : @"dmgame_image_marker";
    NSString *doc = documents_path();
    NSString *gameDir = [[doc stringByAppendingPathComponent:@"games"] stringByAppendingPathComponent:tid];
    NSString *saveDir = [gameDir stringByAppendingPathComponent:@"save"];
    NSString *tempDir = [gameDir stringByAppendingPathComponent:@"temp"];
    NSString *sdDir = [doc stringByAppendingPathComponent:@"sdmc"];
    NSString *sysDir = [doc stringByAppendingPathComponent:@"system"];

    for (NSString *d in @[gameDir, saveDir, tempDir]) {
        [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    }
    exclude_from_backup(@(romfsPath));
    exclude_from_backup(tempDir);
    if (aocPath && *aocPath) exclude_from_backup(@(aocPath));

    // Switch stderr to per-game Documents/games/<TID>/log.txt
    NSString *gameLog = [gameDir stringByAppendingPathComponent:@"log.txt"];
    NSString *prevLog = [gameDir stringByAppendingPathComponent:@"log.prev.txt"];
    [fm removeItemAtPath:prevLog error:nil];
    [fm moveItemAtPath:gameLog toPath:prevLog error:nil];
    fprintf(stderr, "shell: launching %s -> log %s\n", tid.UTF8String, gameLog.UTF8String);
    fflush(stderr);
    if (freopen(gameLog.fileSystemRepresentation, "w", stderr)) {
        setvbuf(stderr, NULL, _IOLBF, 0);
    }

    fprintf(stderr, "shell: CastNX launching %s (framework=%s)\n", tid.UTF8String, fwDir.UTF8String);

    // Apply user settings passed from CastNX Shell UI
    if (language && *language) setenv("DM_LANG", language, 1);
    setenv("DM_SHOW_FPS", showFPS ? "1" : "0", 1);
    setenv("DM_METAL_HUD", metalHUD ? "1" : "0", 1);
    setenv("DM_HUD_PER_LAYER", "1", 1);

    if (extraEnvJSON && *extraEnvJSON) {
        NSData *jsonData = [@(extraEnvJSON) dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *dict = jsonData ? [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil] : nil;
        if ([dict isKindOfClass:NSDictionary.class]) {
            for (id k in dict) {
                if ([k isKindOfClass:NSString.class] && [dict[k] isKindOfClass:NSString.class]) {
                    NSString *ks = (NSString *)k;
                    NSString *vs = (NSString *)dict[k];
                    if (ks.length) setenv(ks.UTF8String, vs.UTF8String, 1);
                }
            }
        }
    }

    // Apply optional user env.txt and framework dm/env.txt (without overwriting explicit UI overrides)
    apply_env_file([gameDir stringByAppendingPathComponent:@"env.txt"]);
    NSString *dmDir = [fwDir stringByAppendingPathComponent:@"dm"];
    apply_env_file([dmDir stringByAppendingPathComponent:@"env.txt"]);

    // Core runtime paths
    setenv("DM_ROMFS", romfsPath, 1);
    setenv("DM_SAVE", saveDir.fileSystemRepresentation, 1);
    setenv("DM_TEMP", tempDir.fileSystemRepresentation, 1);
    setenv("DM_SDCARD", sdDir.fileSystemRepresentation, 1);
    setenv("DM_SYSTEM_DIR", sysDir.fileSystemRepresentation, 1);
    setenv("DM_GUEST_FILE_DIR", NSTemporaryDirectory().fileSystemRepresentation, 1);

    NSString *fontDir = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"dm/font"];
    setenv("DM_FONT_DIR", fontDir.fileSystemRepresentation, 1);
    setenv("DM_NVN_SHMAP", [dmDir stringByAppendingPathComponent:@"shader_map.tsv"].fileSystemRepresentation, 1);

    NSString *psoDir = [fwDir stringByAppendingPathComponent:@"pso"];
    if ([fm fileExistsAtPath:psoDir]) {
        setenv("DM_PSO_BUNDLE", psoDir.fileSystemRepresentation, 1);
    } else {
        unsetenv("DM_PSO_BUNDLE");
    }

    if (aocPath && *aocPath && [fm fileExistsAtPath:@(aocPath)]) {
        setenv("DM_AOC_DIR", aocPath, 1);
    } else {
        unsetenv("DM_AOC_DIR");
    }

    // Shaders live inside romfs.img's DMMSLTR1 trailer unless a legacy msl/ directory is bundled.
    NSString *mslDir = [fwDir stringByAppendingPathComponent:@"msl"];
    if ([fm fileExistsAtPath:mslDir]) {
        setenv("DM_MSL_DIR", mslDir.fileSystemRepresentation, 1);
    } else {
        unsetenv("DM_MSL_DIR");
    }

    chdir(gameDir.fileSystemRepresentation);

    NSString *exePath = [fwDir stringByAppendingPathComponent:fwExeName];
    void *handle = dlopen(exePath.fileSystemRepresentation, RTLD_LAZY);
    if (!handle) {
        return set_err([NSString stringWithFormat:@"dlopen failed for %@: %s",
                        fwExeName, dlerror() ?: "unknown dlopen error"]);
    }

    const int *ver = (const int *)dlsym(handle, "dm_glue_version");
    if (!ver || *ver != DM_GLUE_VERSION) {
        return set_err([NSString stringWithFormat:@"Incompatible framework glue version (%d vs %d)",
                        ver ? *ver : -1, DM_GLUE_VERSION]);
    }

    void *marker = dlsym(handle, markerName.UTF8String);
    if (!marker) {
        return set_err([NSString stringWithFormat:@"Missing image marker %@ in %@", markerName, fwExeName]);
    }
    Dl_info info;
    if (!dladdr(marker, &info) || !info.dli_fbase) {
        return set_err([NSString stringWithFormat:@"dladdr failed for %@", markerName]);
    }

    dm_glue_start_fn startFn = (dm_glue_start_fn)dlsym(handle, "dm_glue_start_game");
    dm_glue_present_fn presentFn = (dm_glue_present_fn)dlsym(handle, "dm_glue_present_game");
    g_focus_fn = (dm_glue_focus_fn)dlsym(handle, "dm_glue_focus_event");
    if (!startFn || !presentFn) {
        return set_err(@"Framework is missing dm_glue_start_game or dm_glue_present_game.");
    }

    const char *argv[2] = {"dmhost", dmDir.fileSystemRepresentation};
    fprintf(stderr, "shell: dlopen OK (image=%p), starting preload from %s\n", info.dli_fbase, dmDir.fileSystemRepresentation);
    const char *startErr = startFn(argv, 2, info.dli_fbase);
    if (startErr) {
        return set_err(@(startErr));
    }

    g_game_running = 1;
    presentFn(window);
    return NULL;
}

void castnx_shell_focus_event(int ev) {
    if (g_game_running && g_focus_fn) {
        g_focus_fn(ev);
    }
}

int castnx_shell_game_running(void) {
    return g_game_running;
}
