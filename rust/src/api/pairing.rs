//! Before there is a link: the code, and whether the desktop behind it answers.
use super::types::*;
use crate::{link::Link, pair};
use flutter_rust_bridge::frb;

#[derive(Debug, Clone, PartialEq)]
pub struct Invite {
    pub urls: Vec<String>,
    pub token: String,
}

/// `terminalvibe://connect?url=…&token=…`
#[frb(sync)]
pub fn read_code(code: String) -> Result<Invite, LinkError> {
    let p = pair::parse(&code)?;
    Ok(Invite {
        urls: p.urls,
        token: p.token,
    })
}
/// An address and a key as they were typed.
#[frb(sync)]
pub fn read_typed(address: String, key: String) -> Result<Invite, LinkError> {
    Ok(Invite {
        urls: vec![pair::address(&address)?],
        token: pair::key(&key)?,
    })
}
/// The desktop's name, if one of the addresses leads to it and the key is right.
pub fn greet(invite: Invite) -> Result<String, LinkError> {
    Ok(Link::new(invite.urls, invite.token).find()?.name)
}
#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
