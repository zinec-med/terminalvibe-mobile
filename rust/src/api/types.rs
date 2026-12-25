//! What Dart is given. Plain values: made here, drawn there.
use flutter_rust_bridge::frb;

// ── The link ──
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LinkState {
    Connecting,
    Online,
    Offline,
    Unpaired,
}
#[derive(Debug, Clone, PartialEq)]
pub struct LinkStatus {
    pub state: LinkState,
    pub name: String,
    pub address: String,
    pub error: String,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailKind {
    Offline,
    Unpaired,
    Refused,
    Input,
}
/// What went wrong, in words for the user.
#[derive(Debug, Clone, PartialEq)]
pub struct LinkError {
    pub kind: FailKind,
    pub message: String,
}
impl From<String> for LinkError {
    fn from(message: String) -> Self {
        LinkError {
            kind: FailKind::Input,
            message,
        }
    }
}
/// For the pages the desktop draws (live blocks), which ask it themselves.
#[derive(Debug, Clone, PartialEq)]
pub struct WebAccess {
    pub base: String,
    pub token: String,
}

// ── Lists ──
#[derive(Debug, Clone, PartialEq)]
pub struct ThreadRow {
    pub id: String,
    pub title: String,
    pub folder: String,
    pub cwd: String,
    pub branch: String,
    pub updated: i64,
    pub workspace: String,
    pub working: bool,
    pub since: i64,
    pub harness: String,
    pub icon: String,
    /** All that worked in it, the newest first. */
    pub agents: Vec<String>,
    pub model: String,
    pub pinned: bool,
    pub open: bool,
    pub settled: bool,
    pub asks: bool,
    pub draft: bool,
    pub done: bool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Threads {
    pub rows: Vec<ThreadRow>,
    /** From the last visit: the desktop hasn't answered yet. */
    pub old: bool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct TerminalRow {
    pub id: String,
    pub workspace_id: String,
    pub workspace: String,
    pub label: String,
    pub cwd: String,
    pub shell: String,
    pub ssh_host: Option<String>,
    pub locked: bool,
    pub updated: i64,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Workspace {
    pub id: String,
    pub label: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Project {
    pub path: String,
    pub name: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct SshHost {
    pub name: String,
    pub host: String,
    pub user: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AttentionKind {
    Asks,
    Done,
}
/// Something worth a notification.
#[derive(Debug, Clone, PartialEq)]
pub struct Attention {
    pub kind: AttentionKind,
    pub thread: String,
    pub title: String,
    pub text: String,
}

// ── A thread ──
#[derive(Debug, Clone, PartialEq)]
pub struct AskOption {
    pub label: String,
    pub desc: String,
    /** Sends the ticked ones. */
    pub submit: bool,
    /** Takes a typed answer. */
    pub input: bool,
    pub checked: bool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Ask {
    pub id: String,
    pub question: String,
    pub detail: Vec<String>,
    pub multi: bool,
    pub options: Vec<AskOption>,
}
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Picks {
    pub harness: String,
    pub model: String,
    pub effort: String,
    pub access: String,
    pub model_name: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Queued {
    pub id: String,
    pub text: String,
    /** 0: when the agent is done. */
    pub send_at: i64,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Side {
    pub id: String,
    pub title: String,
    pub state: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Parent {
    pub id: String,
    pub title: String,
    /** A side chat of it; else a subagent's thread. */
    pub side: bool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Task {
    pub id: String,
    pub description: String,
    pub started_at: i64,
    /** Its thread, if it has one. */
    pub sub: Option<SubRef>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Proc {
    pub pid: i64,
    pub command: String,
    pub urls: Vec<String>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct ThreadHead {
    pub id: String,
    pub title: String,
    pub cwd: String,
    pub branch: String,
    pub working: bool,
    pub starting: bool,
    pub since: i64,
    pub label: String,
    pub ask: Option<Ask>,
    pub picks: Picks,
    pub agent: String,
    pub queued: Vec<Queued>,
    pub queue_paused: bool,
    pub pinned: bool,
    pub settled: bool,
    pub interrupted: bool,
    pub fork_of: Option<String>,
    pub parent: Option<Parent>,
    pub sides: Vec<Side>,
    pub brought_back: Option<String>,
    pub tasks: Vec<Task>,
    pub procs: Vec<Proc>,
}
/// A thread as it is now: entries from `from` on are replaced by these.
#[derive(Debug, Clone, PartialEq)]
pub struct ThreadUpdate {
    pub head: ThreadHead,
    pub from: u32,
    pub entries: Vec<Entry>,
    /** From the last visit. */
    pub old: bool,
    /** The desktop has no such thread. */
    pub gone: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EntryKind {
    User,
    Reply,
    Steps,
    Questions,
    Changes,
    Event,
    Error,
    Handover,
    Trimmed,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    pub kind: EntryKind,
    /// Stays the same while the thread grows.
    pub key: String,
    pub at: i64,
    pub text: String,
    /// User: pictures sent along. Paths on the desktop.
    pub images: Vec<String>,
    /// User: what was filled in in a live block.
    pub answers: Vec<Answered>,
    /// User: sent, and not taken in by the agent yet.
    pub pending: bool,
    /// User: sent while the agent worked.
    pub steered: bool,
    /// Reply.
    pub blocks: Vec<Block>,
    /// Reply: where a fork would start.
    pub fork: Option<ForkPoint>,
    pub steps: Vec<Step>,
    pub files: Vec<FileChange>,
    /// Event: compact, bg, agent. Handover: the agent's id.
    pub tag: String,
    /// Event: completed, failed, stopped.
    pub status: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Answered {
    pub question: String,
    pub answer: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct ForkPoint {
    pub segment: i64,
    pub item: i64,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlockKind {
    Text,
    Code,
    Live,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Block {
    pub kind: BlockKind,
    pub text: String,
    pub lang: String,
    /** Its fence isn't closed yet. */
    pub open: bool,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StepKind {
    Thinking,
    Command,
    Read,
    Edit,
    Search,
    Web,
    Look,
    Agent,
    Tool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Step {
    pub kind: StepKind,
    pub name: String,
    pub summary: String,
    pub detail: String,
    pub output: String,
    pub failed: bool,
    pub running: bool,
    pub files: Vec<FileChange>,
    pub sub: Option<SubRef>,
}
/// What opens a subagent's own thread.
#[derive(Debug, Clone, PartialEq)]
pub struct SubRef {
    pub call: String,
    pub harness: String,
    pub session: String,
    pub title: String,
    pub model: String,
    pub delegated: bool,
    pub since: String,
    pub status: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct FileChange {
    pub path: String,
    pub added: i64,
    pub removed: i64,
    pub patch: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RowKind {
    Same,
    Added,
    Removed,
    Hunk,
    Note,
}
#[derive(Debug, Clone, PartialEq)]
pub struct DiffRow {
    pub kind: RowKind,
    /// The line's number in the new file, or in the old one if it was removed. 0: it has none.
    pub line: u32,
    pub text: String,
}

// ── Writing ──
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendMode {
    Send,
    Steer,
    Queue,
    Schedule,
}
#[derive(Debug, Clone)]
pub struct Photo {
    pub name: String,
    pub bytes: Vec<u8>,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HintKind {
    File,
    Command,
    Skill,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Hint {
    pub name: String,
    pub description: String,
    pub folder: bool,
    pub skill: bool,
}
#[derive(Debug, Clone, PartialEq)]
pub struct CommandInfo {
    pub name: String,
    pub description: Option<String>,
    pub skill: bool,
    pub agent: String,
    pub path: String,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileState {
    Text,
    Folder,
    Missing,
    Unreadable,
}
#[derive(Debug, Clone, PartialEq)]
pub struct FileView {
    pub state: FileState,
    pub path: String,
    pub line: i64,
    pub text: String,
    pub truncated: bool,
}

// ── Agents ──
#[derive(Debug, Clone, PartialEq)]
pub struct Choice {
    pub id: String,
    pub name: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Model {
    pub id: String,
    pub name: String,
    pub efforts: Vec<Choice>,
    pub default_effort: String,
}
#[derive(Debug, Clone, PartialEq)]
pub struct AgentInfo {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub models: Vec<Model>,
    pub access: Vec<Choice>,
}

// ── The window ──
/// A part of the window's picture that is new: a PNG or a JPEG, and where it goes.
#[derive(Debug, Clone, PartialEq)]
pub struct Patch {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
    pub bytes: Vec<u8>,
}
#[derive(Debug, Clone, PartialEq)]
pub struct Look {
    /// Which picture this is: the next question names it.
    pub n: i64,
    pub w: i32,
    pub h: i32,
    /// How many of the window's pixels make one of these, each way.
    pub by: i32,
    /// Nothing of what was there before stays.
    pub whole: bool,
    /// What it is a picture of, as JSON.
    pub about: String,
    pub parts: Vec<Patch>,
}

// ── Terminals ──
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TermKind {
    /** Clear, then draw this. */
    Screen,
    Output,
    /** Can't be reached; it goes on by itself. */
    Offline,
    Closed,
}
#[derive(Debug, Clone, PartialEq)]
pub struct TermEvent {
    pub kind: TermKind,
    pub text: String,
    pub cols: u32,
    pub rows: u32,
}
/// The desktop's terminal colours, 0xRRGGBB.
#[derive(Debug, Clone, PartialEq)]
pub struct TermLook {
    pub background: u32,
    pub foreground: u32,
    pub cursor: u32,
    pub selection: u32,
    /** Black to white, then the bright ones. */
    pub palette: Vec<u32>,
    pub cursor_style: String,
    pub cursor_blink: bool,
}

#[frb(sync)]
pub fn diff_rows(patch: String) -> Vec<DiffRow> {
    crate::diff::rows(&patch)
}
