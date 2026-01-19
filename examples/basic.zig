const std = @import("std");

const slab = @import("slab");

pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();

    var ui = slab.Slab.init(arena.allocator());

    // Status bar: [icon] [spacer] [clock] [spacer] [icon] [icon]
    const left_icon = try ui.createNode(.{ .width = 20, .height = 20 });
    const clock = try ui.createNode(.{ .width = 60, .height = 20 });
    const right_icon1 = try ui.createNode(.{ .width = 20, .height = 20 });
    const right_icon2 = try ui.createNode(.{ .width = 20, .height = 20 });

    const root = try ui.createNode(.{
        .width = 300,
        .height = 20,
        .direction = .row,
        .alignment = .{ .x = .space_between },
    });
    try ui.setChildren(root, &.{ left_icon, clock, right_icon1, right_icon2 });

    ui.compute(root);

    printBox("left_icon ", ui.getBox(left_icon));
    printBox("clock     ", ui.getBox(clock));
    printBox("right_icon1", ui.getBox(right_icon1));
    printBox("right_icon2", ui.getBox(right_icon2));
}

fn printBox(name: []const u8, box: slab.Box) void {
    std.debug.print("{s}: {d}x{d} at ({d}, {d})\n", .{ name, box.width, box.height, box.x, box.y });
}
