//! JSON Ref for mana (refcounted document / lazy Lua view).

const std = @import("std");
const zlua = @import("zlua");

const JsonRef = @This();

gpa: std.mem.Allocator,
refs: std.atomic.Value(usize),
value: std.json.Value,

// Take ownership of `value`.  Initial refcount is 1.
pub fn init(gpa: std.mem.Allocator, value: std.json.Value) std.mem.Allocator.Error!*JsonRef {
    const self = try gpa.create(JsonRef);
    self.* = .{
        .gpa = gpa,
        .refs = .init(1),
        .value = value,
    };
    return self;
}

// Bump the refcount.  Returns `self` for fluent use.
pub fn retain(self: *JsonRef) *JsonRef {
    _ = self.refs.fetchAdd(1, .monotonic);
    return self;
}

// Drop a reference.  When the count reaches zero the value tree and the
// `Ref` allocation itself are freed.
pub fn release(self: *JsonRef) void {
    if (self.refs.fetchSub(1, .release) == 1) {
        // Synchronise with the last retain so value accesses happen-before free.
        _ = self.refs.load(.acquire);
        free(self.gpa, &self.value);
        self.gpa.destroy(self);
    }
}

pub fn get(self: *const JsonRef) *const std.json.Value {
    return &self.value;
}

pub fn getMut(self: *JsonRef) *std.json.Value {
    return &self.value;
}

pub fn free(gpa: std.mem.Allocator, jv: *std.json.Value) void {
    const Frame = struct {
        value: *std.json.Value,
        // When true, children have been pushed; deinit the container and pop.
        finishing: bool,
    };

    var stack: std.ArrayList(Frame) = .empty;
    defer stack.deinit(gpa);

    stack.append(gpa, .{ .value = jv, .finishing = false }) catch {
        freeRecursive(gpa, jv);
        return;
    };

    while (stack.items.len > 0) {
        const top = &stack.items[stack.items.len - 1];

        if (top.finishing) {
            switch (top.value.*) {
                .array => |*a| a.deinit(),
                .object => |*o| o.deinit(gpa),
                else => {},
            }
            top.value.* = .null;
            _ = stack.pop();
            continue;
        }

        switch (top.value.*) {
            .number_string, .string => |s| {
                gpa.free(s);
                top.value.* = .null;
                _ = stack.pop();
            },
            .array => |*a| {
                // Push children first; when we return here finishing is set.
                // Capture index before appends - ArrayList growth would invalidate `top`.
                const frame_i = stack.items.len - 1;
                for (a.items) |*item| stack.append(gpa, .{ .value = item, .finishing = false }) catch freeRecursive(gpa, item);
                stack.items[frame_i].finishing = true;
            },
            .object => |*o| {
                // Free keys now (ObjectMap.deinit does not).  Push values so
                // they are freed before we deinit the map storage.
                const frame_i = stack.items.len - 1;
                var it = o.iterator();
                while (it.next()) |entry| {
                    gpa.free(entry.key_ptr.*);
                    entry.key_ptr.* = "";
                    stack.append(gpa, .{ .value = entry.value_ptr, .finishing = false }) catch {
                        freeRecursive(gpa, entry.value_ptr);
                    };
                }
                stack.items[frame_i].finishing = true;
            },
            // null, bool, integer, float
            else => _ = stack.pop(),
        }
    }
}

fn freeRecursive(gpa: std.mem.Allocator, jv: *std.json.Value) void {
    switch (jv.*) {
        .number_string, .string => |s| gpa.free(s),
        .array => |*a| {
            for (a.items) |*item| freeRecursive(gpa, item);
            a.deinit();
        },
        .object => |*o| {
            var it = o.iterator();
            while (it.next()) |*entry| {
                gpa.free(entry.key_ptr.*);
                freeRecursive(gpa, entry.value_ptr);
            }
            o.deinit(gpa);
        },
        else => {},
    }
    jv.* = .null;
}
