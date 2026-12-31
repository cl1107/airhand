//! Local-only credential editor. Never send its keystrokes over the input
//! lane; the link, not this panel, decides whether a future host may unlock.
use super::*;
use crate::unlock_store;
use gpui_kit::component::Disableable;
use zeroize::Zeroizing;

#[derive(Default)]
pub(super) struct Unlock {
    pub(super) offered: bool,
    pub(super) field: Option<Entity<InputState>>,
    stored: Option<bool>,
    busy: bool,
    error: bool,
}

impl Remote {
    fn unlock_key(&self, sid: u32) -> Option<&str> {
        if !self.in_control_mode() || !self.unlock.offered {
            return None;
        }
        self.connection
            .as_ref()
            .filter(|c| c.info.sid == sid)
            .map(|c| c.info.host_key.as_str())
    }

    pub(super) fn open_unlock(&mut self, sid: u32, w: &mut Window, cx: &mut Context<Self>) {
        let Some(key) = self.unlock_key(sid).map(str::to_owned) else {
            return;
        };
        self.release();
        self.stop_sharing();
        self.stop_capture();
        let field = cx.new(|cx| {
            InputState::new(w, cx)
                .masked(true)
                .placeholder(tr("被控端登录密码 / PIN", "Host login password / PIN"))
                .validate(|s, _| s.len() <= 1024 && !s.contains(['\0', '\n', '\r']))
        });
        cx.focus_view(&field, w);
        self.unlock.field = Some(field);
        if !self.unlock.busy {
            self.unlock.stored = None;
            self.unlock.busy = true;
            self.unlock.error = false;
            let check_key = key.clone();
            let task = cx.background_spawn(async move { unlock_store::stored(&check_key) });
            cx.spawn(async move |this, cx| {
                let stored = task.await;
                let _ = this.update(cx, |this, cx| {
                    if this.unlock_key(sid) == Some(&key) {
                        this.unlock.busy = false;
                        this.unlock.stored = stored.ok();
                        this.unlock.error = this.unlock.stored.is_none();
                        cx.notify();
                    }
                });
            })
            .detach();
        }
    }

    fn configure_unlock(&mut self, sid: u32, remove: bool, w: &mut Window, cx: &mut Context<Self>) {
        if self.dock.panel != Some(Panel::Unlock)
            || self.unlock.busy
            || self.unlock.stored.is_none()
            || (remove && self.unlock.stored != Some(true))
        {
            return;
        }
        let Some(key) = self.unlock_key(sid).map(str::to_owned) else {
            return;
        };
        let Some(field) = self.unlock.field.as_ref() else {
            return;
        };
        let password = if remove {
            None
        } else {
            let value = Zeroizing::new(field.read(cx).value().to_string());
            if value.is_empty() || value.len() > 1024 || value.contains('\0') {
                return;
            }
            Some(value)
        };
        // Drop the editor (including undo history); never show a stored password.
        self.unlock.field = None;
        self.unlock.busy = true;
        self.unlock.error = false;
        let target = key.clone();
        let task = cx.background_spawn(async move {
            match password {
                Some(value) => unlock_store::save(&target, &value),
                None => unlock_store::remove(&target),
            }
        });
        cx.spawn_in(w, async move |this, cx| {
            let success = task.await.is_ok();
            let _ = this.update_in(cx, |this, w, cx| {
                if this.unlock_key(sid) != Some(&key) {
                    return;
                }
                this.unlock.busy = false;
                this.unlock.error = !success;
                if success {
                    this.unlock.stored = Some(!remove);
                }
                if this.dock.panel == Some(Panel::Unlock) {
                    this.dismiss_panel(w, cx);
                }
                this.notice = Some(
                    if !success {
                        tr(
                            "无法访问本机系统凭据库，请重试。",
                            "Could not access the local credential store. Please retry.",
                        )
                    } else if remove {
                        tr(
                            "已从本机凭据库移除自动解锁密码。",
                            "Auto-unlock password removed from this computer.",
                        )
                    } else {
                        tr(
                            "已保存，下次连接此设备时尝试解锁。",
                            "Saved. Airhand will try to unlock this device on the next connection.",
                        )
                    }
                    .into(),
                );
                cx.notify();
            });
        })
        .detach();
        cx.notify();
    }

    pub(super) fn unlock_panel(&self, sid: u32, cx: &Context<Self>) -> Div {
        let ready = !self.unlock.busy && self.unlock.stored.is_some();
        let saved = self.unlock.stored == Some(true);
        let mut panel = column().gap_2().w_full().child(note(tr(
            "仅保存在本机系统凭据库，绑定当前被控端公钥。下次远程控制连接时，仅在对方锁屏且支持时尝试一次。",
            "Stored only in this computer’s credential store, bound to this host’s public key. On the next control connection, try once only if the host supports unlock and is locked.",
        )));
        if saved {
            panel = panel.child(note(tr(
                "此设备已开启自动解锁。",
                "Auto-unlock is enabled for this host.",
            )));
        }
        if self.unlock.error {
            panel = panel.child(note(tr(
                "凭据库不可用，关闭后重试。",
                "Credential store unavailable. Close and reopen to retry.",
            )));
        }
        if let Some(field) = &self.unlock.field {
            panel = panel.child(Input::new(field).disabled(!ready));
        }
        panel.child(
            tools::line()
                .child(
                    tools::toggle(
                        cx,
                        "save-unlock",
                        if saved {
                            tr("更新密码", "Update password")
                        } else {
                            tr("保存并开启", "Save and enable")
                        },
                        false,
                    )
                    .disabled(!ready)
                    .on_click(
                        cx.listener(move |this, _, w, cx| this.configure_unlock(sid, false, w, cx)),
                    ),
                )
                .when(saved, |row| {
                    row.child(
                        tools::toggle(
                            cx,
                            "remove-unlock",
                            tr("关闭自动解锁", "Disable auto-unlock"),
                            false,
                        )
                        .disabled(!ready)
                        .on_click(cx.listener(move |this, _, w, cx| {
                            this.configure_unlock(sid, true, w, cx)
                        })),
                    )
                }),
        )
    }
}
