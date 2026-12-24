//! Local terminal helpers for interactive Docker hijack sessions.
//!
//! Provides TTY detection, raw-mode enter/restore, and window-size queries
//! used by docker.zig when hijack_mode=session is attached to a real terminal.
//! Linux-only (matches mana's platform scope).

const std = @import("std");

pub const Winsize = struct {
    rows: u16,
    cols: u16,
};

// True when `fd` refers to a terminal.
pub fn isTty(fd: std.posix.fd_t) bool {
    return if (std.c.isatty(fd) == 1) true else false;
}

// Read current termios attributes for `fd`.
pub fn getTermios(fd: std.posix.fd_t) !std.posix.termios {
    return std.posix.tcgetattr(fd);
}

// Apply termios attributes to `fd` immediately.
pub fn setTermios(fd: std.posix.fd_t, term: std.posix.termios) !void {
    try std.posix.tcsetattr(fd, std.posix.TCSA.NOW, term);
}

// Enter raw mode on `fd` (clear ICANON/ECHO/ISIG and related cooked flags).
// Returns the previous attributes so the caller can restore them.
// Matches the flags the official Docker CLI uses for interactive attach.
pub fn enterRawMode(fd: std.posix.fd_t) !std.posix.termios {
    const saved = try getTermios(fd);
    var raw = saved;

    // Input flags: no break, no CR->NL, no parity check, no strip, no flow ctrl.
    raw.iflag.BRKINT = false;
    raw.iflag.ICRNL = false;
    raw.iflag.INPCK = false;
    raw.iflag.ISTRIP = false;
    raw.iflag.IXON = false;

    // Output flags: leave as-is (Docker CLI typically leaves OPOST alone for
    // the local side so newlines still expand; disable if full cfmakeraw is
    // preferred).
    // raw.oflag.OPOST = false;

    // Control flags: 8-bit chars.
    raw.cflag.CSIZE = .CS8;

    // Local flags: no echo, no canonical, no signal chars, no extended.
    raw.lflag.ECHO = false;
    raw.lflag.ICANON = false;
    raw.lflag.ISIG = false;
    raw.lflag.IEXTEN = false;

    // Non-blocking single-byte reads: return as soon as 1 byte is available.
    raw.cc[@backingInt(std.posix.V.MIN)] = 1;
    raw.cc[@backingInt(std.posix.V.TIME)] = 0;

    try setTermios(fd, raw);
    return saved;
}

// Restore previously saved termios attributes on `fd`.
// Swallows errors so it is safe to call from defer / cleanup paths.
pub fn restoreTermios(fd: std.posix.fd_t, saved: std.posix.termios) void {
    std.posix.tcsetattr(fd, std.posix.TCSA.NOW, saved) catch {};
}

// Query terminal window size via TIOCGWINSZ.
pub fn getWinsize(fd: std.posix.fd_t) !Winsize {
    var ws: std.posix.winsize = std.mem.zeroes(std.posix.winsize);
    // TIOCGWINSZ value is architecture-stable on Linux; prefer the named
    // constant when the stdlib exposes it.
    const tio = if (@hasDecl(std.os.linux.T, "IOCGWINSZ"))
        std.os.linux.T.IOCGWINSZ
    else
        @as(u32, 0x5413);
    const rc = std.os.linux.ioctl(fd, tio, @intFromPtr(&ws));
    if (std.posix.errno(rc) != .SUCCESS) return error.WinsizeFailed;
    return .{
        .rows = ws.row,
        .cols = ws.col,
    };
}
