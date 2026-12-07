//! Real streaming build process runner with process-tree cancellation and Tauri event emission.

use castnx_core::brand::PlatformTarget;
use castnx_core::build_log::{self, BuildProgressUpdate, ExportFailureInfo, ExportMilestoneKind};
use castnx_core::windows_engines::PlannedCommand;
use serde::Serialize;
use std::fs;
use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Arc;
use tauri::{AppHandle, Emitter};

pub const BUILD_EVENT_CHANNEL: &str = "castnx://build-event";

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "event", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum BuildStreamEvent {
    Started {
        platform: PlatformTarget,
        summary: String,
    },
    Progress {
        platform: PlatformTarget,
        update: BuildProgressUpdate,
    },
    Completed {
        platform: PlatformTarget,
        output_dir: String,
    },
    Failed {
        platform: PlatformTarget,
        failure: ExportFailureInfo,
    },
    Cancelled {
        platform: PlatformTarget,
    },
}

#[derive(Default)]
pub struct ActiveBuildController {
    active_pid: Arc<AtomicU32>,
    cancelled: Arc<AtomicBool>,
}

impl ActiveBuildController {
    pub fn cancel(&self) -> bool {
        self.cancelled.store(true, Ordering::SeqCst);
        let pid = self.active_pid.load(Ordering::SeqCst);
        if pid == 0 {
            return false;
        }
        terminate_process_tree(pid);
        true
    }

    pub fn spawn_planned_queue(
        &self,
        app: AppHandle,
        plans: Vec<PlannedCommand>,
    ) -> Result<(), String> {
        if self.active_pid.load(Ordering::SeqCst) != 0 {
            return Err("已有出包任务正在进行中，请先等待完成或取消".into());
        }
        self.cancelled.store(false, Ordering::SeqCst);
        let active_pid = Arc::clone(&self.active_pid);
        let cancelled = Arc::clone(&self.cancelled);

        std::thread::spawn(move || {
            for plan in plans {
                if cancelled.load(Ordering::SeqCst) {
                    let _ = app.emit(
                        BUILD_EVENT_CHANNEL,
                        BuildStreamEvent::Cancelled {
                            platform: plan.platform,
                        },
                    );
                    break;
                }
                let ok = run_single_plan(&app, &plan, &active_pid, &cancelled);
                if !ok {
                    break;
                }
            }
            active_pid.store(0, Ordering::SeqCst);
        });
        Ok(())
    }
}

fn run_single_plan(
    app: &AppHandle,
    plan: &PlannedCommand,
    active_pid: &AtomicU32,
    cancelled: &AtomicBool,
) -> bool {
    let _ = fs::create_dir_all(&plan.output_dir);
    let _ = app.emit(
        BUILD_EVENT_CHANNEL,
        BuildStreamEvent::Started {
            platform: plan.platform,
            summary: plan.summary.clone(),
        },
    );

    let mut cmd = Command::new(&plan.executable);
    cmd.args(&plan.arguments)
        .current_dir(&plan.working_dir)
        .envs(&plan.env_overrides)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = match cmd.spawn() {
        Ok(c) => c,
        Err(err) => {
            let logs = vec![format!("无法启动 {}：{err}", plan.executable)];
            let failure = build_log::classify_failure(
                &logs,
                plan.platform,
                ExportMilestoneKind::CheckProfileAndExtract,
            );
            let _ = app.emit(
                BUILD_EVENT_CHANNEL,
                BuildStreamEvent::Failed {
                    platform: plan.platform,
                    failure,
                },
            );
            return false;
        }
    };

    active_pid.store(child.id(), Ordering::SeqCst);
    let mut logs: Vec<String> = Vec::new();
    let mut last_milestone = ExportMilestoneKind::CheckProfileAndExtract;

    if let Some(stdout) = child.stdout.take() {
        let reader = BufReader::new(stdout);
        for line in reader.lines().map_while(Result::ok) {
            logs.push(line.clone());
            if let Some(update) = build_log::parse_line(&line, plan.platform) {
                if let Some(ms) = update.milestone {
                    last_milestone = ms;
                }
                let _ = app.emit(
                    BUILD_EVENT_CHANNEL,
                    BuildStreamEvent::Progress {
                        platform: plan.platform,
                        update,
                    },
                );
            }
        }
    }

    if let Some(stderr) = child.stderr.take() {
        let reader = BufReader::new(stderr);
        for line in reader.lines().map_while(Result::ok) {
            logs.push(line.clone());
            if let Some(update) = build_log::parse_line(&line, plan.platform) {
                if let Some(ms) = update.milestone {
                    last_milestone = ms;
                }
                let _ = app.emit(
                    BUILD_EVENT_CHANNEL,
                    BuildStreamEvent::Progress {
                        platform: plan.platform,
                        update,
                    },
                );
            }
        }
    }

    let status = child.wait();
    active_pid.store(0, Ordering::SeqCst);

    if cancelled.load(Ordering::SeqCst) {
        let _ = app.emit(
            BUILD_EVENT_CHANNEL,
            BuildStreamEvent::Cancelled {
                platform: plan.platform,
            },
        );
        return false;
    }

    match status {
        Ok(s) if s.success() => {
            let _ = app.emit(
                BUILD_EVENT_CHANNEL,
                BuildStreamEvent::Completed {
                    platform: plan.platform,
                    output_dir: plan.output_dir.clone(),
                },
            );
            true
        }
        _ => {
            let failure = build_log::classify_failure(&logs, plan.platform, last_milestone);
            let _ = app.emit(
                BUILD_EVENT_CHANNEL,
                BuildStreamEvent::Failed {
                    platform: plan.platform,
                    failure,
                },
            );
            false
        }
    }
}

fn terminate_process_tree(pid: u32) {
    #[cfg(target_os = "windows")]
    {
        let _ = Command::new("taskkill")
            .args(["/F", "/T", "/PID", &pid.to_string()])
            .status();
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = Command::new("kill")
            .args(["-TERM", &pid.to_string()])
            .status();
    }
}
