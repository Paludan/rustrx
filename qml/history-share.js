// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// What an invitation hands over of an encrypted room's earlier messages
// (MSC4268, 0.9). The SDK does the sharing itself (the client builder's
// with_enable_share_history_on_invite, session.rs): Room::invite_user_by_id
// sends the invitee the keys of the room's history, and the join that
// follows an invitation takes them. It shares only where the room's
// history visibility is "shared" or "world_readable" now
// (shared_room_history.rs), and of those keys only the ones made while it
// was (MSC3061, each key's shared_history flag). The invitation dialog
// says which, from the room's settings (the core's room_settings).
//
//   "keys"  encrypted, the history is for members: earlier messages go along
//   "none"  encrypted, the history only from the invitation or the join on
//   ""      not encrypted (the server shows the history) or not known yet
function inviteShares(encrypted, visibility) {
    if (encrypted !== true || !visibility) return ""
    if (visibility === "shared" || visibility === "world_readable") return "keys"
    return "none"
}
