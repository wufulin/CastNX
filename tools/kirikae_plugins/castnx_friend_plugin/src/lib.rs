// MIT License
// Copyright (c) 2026 CastNX Contributors
//
// Minimal Kirikae `--plugin` crate implementing Horizon's `friend:*` (`IServiceCreator`,
// `IFriendService`, `INotificationService`) as an offline empty friend service.
// Unblocks Switch titles such as Pokémon Sword (`0100ABF008968000`) whose startup invokes
// `nn::friends::GetFriendList` via `friend:u` cmd 0 (`CreateFriendService`).

use std::sync::Arc;

use kirikae_rt::cpu::Cpu;
use kirikae_rt::services::stub::{unimplemented, Stub};
use kirikae_rt::services::{register, Reply, Request, Service};

pub fn install() {
    register("friend:u", || Arc::new(FriendServiceCreator { name: "friend:u" }));
    register("friend:v", || Arc::new(FriendServiceCreator { name: "friend:v" }));
    register("friend:m", || Arc::new(FriendServiceCreator { name: "friend:m" }));
    register("friend:s", || Arc::new(FriendServiceCreator { name: "friend:s" }));
    register("friend:a", || Arc::new(FriendServiceCreator { name: "friend:a" }));
    eprintln!("castnx-friend-plugin: registered offline friend:* service");
}

struct FriendServiceCreator {
    name: &'static str,
}

impl Service for FriendServiceCreator {
    fn name(&self) -> String {
        self.name.into()
    }

    fn call(&self, c: &mut Cpu, req: &Request) -> Reply {
        match req.cmd {
            // CreateFriendService -> IFriendService
            0 => Reply::ok().object(Arc::new(FriendService)),
            // CreateNotificationService -> INotificationService
            1 => Reply::ok().object(Arc::new(NotificationService)),
            // CreateDaemonSuspendSessionService -> IDaemonSuspendSessionService
            2 => Reply::ok().object(Arc::new(Stub::new("friend/IDaemonSuspendSessionService"))),
            _ => unimplemented(self.name, c, req),
        }
    }
}

struct FriendService;

impl Service for FriendService {
    fn name(&self) -> String {
        "friend/IFriendService".into()
    }

    fn call(&self, c: &mut Cpu, req: &Request) -> Reply {
        match req.cmd {
            // GetCompletionEvent -> readable event handle (signaled so waits return immediately)
            0 => Reply::ok().copy_handle(c.process().create_event(true)),
            // Cancel / GetProgress / offline no-op mutations
            1 | 2 | 10102 | 10200 | 10500 | 10600 | 10601 | 10610 | 10703 => Reply::ok(),
            // GetFriendListIds / GetFriendList / GetBlockedUserList* / GetFriendCount / GetFriendDetailedInfo
            10100 | 10101 | 10110 | 10400 | 10401 | 10800 | 20100 => {
                if let Some(out) = req.out_buf(0) {
                    let len = (out.size as usize).min(0x4000);
                    if len > 0 {
                        c.process().memory.write(out.addr, &vec![0u8; len]);
                    }
                }
                Reply::ok().u32(0)
            }
            // GetPlayHistoryRegistrationKey / WithNetworkServiceAccountId
            10700 | 10702 => {
                if let Some(out) = req.out_buf(0) {
                    let len = (out.size as usize).min(0x40);
                    if len > 0 {
                        c.process().memory.write(out.addr, &vec![0u8; len]);
                    }
                }
                Reply::ok()
            }
            // GetPlayHistoryStatistics
            10701 => Reply::ok().bytes(&[0u8; 0x18]),
            // CreateNotificationService
            30100 => Reply::ok().object(Arc::new(NotificationService)),
            _ => unimplemented("friend/IFriendService", c, req),
        }
    }
}

struct NotificationService;

impl Service for NotificationService {
    fn name(&self) -> String {
        "friend/INotificationService".into()
    }

    fn call(&self, c: &mut Cpu, req: &Request) -> Reply {
        match req.cmd {
            // GetEvent -> unsignaled event handle
            0 => Reply::ok().copy_handle(c.process().create_event(false)),
            // Clear
            1 => Reply::ok(),
            // Pop -> empty NotificationInfo (16 bytes)
            2 => Reply::ok().bytes(&[0u8; 0x10]),
            _ => unimplemented("friend/INotificationService", c, req),
        }
    }
}
