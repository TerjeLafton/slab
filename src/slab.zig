const std = @import("std");
const Allocator = std.mem.Allocator;
const expectEqual = std.testing.expectEqual;

pub const Slab = struct {
    allocator: Allocator,
    nodes: std.ArrayList(Node),

    pub fn init(allocator: Allocator) Slab {
        return .{
            .allocator = allocator,
            .nodes = .{},
        };
    }

    pub fn deinit(self: *Slab) void {
        for (self.nodes.items) |node| {
            if (node.children.len > 0) {
                self.allocator.free(node.children);
            }
        }
        self.nodes.deinit(self.allocator);
    }

    pub fn createNode(self: *Slab, style: Style) Allocator.Error!NodeId {
        const index = self.nodes.items.len;
        try self.nodes.append(self.allocator, .{
            .style = style,
            .children = &.{},
            .box = .{},
        });
        return @enumFromInt(index);
    }

    pub fn setChildren(self: *Slab, parent: NodeId, children: []const NodeId) Allocator.Error!void {
        const node = &self.nodes.items[@intFromEnum(parent)];
        if (node.children.len > 0) {
            self.allocator.free(node.children);
        }
        const owned = try self.allocator.dupe(NodeId, children);
        node.children = owned;
    }

    pub fn compute(self: *Slab, root: NodeId) void {
        const root_node = self.nodes.items[@intFromEnum(root)];
        self.computeInternal(root, 0, 0, root_node.style.width, root_node.style.height);
    }

    fn computeInternal(self: *Slab, id: NodeId, x: f32, y: f32, width: f32, height: f32) void {
        const node = &self.nodes.items[@intFromEnum(id)];
        const padding = node.style.padding;
        const is_row = node.style.direction == .row;

        node.box = .{ .x = x, .y = y, .width = width, .height = height };

        if (node.children.len == 0) return;

        const content_x = x + padding.left;
        const content_y = y + padding.top;
        const main_available = if (is_row)
            width - padding.left - padding.right
        else
            height - padding.top - padding.bottom;
        const cross_available = if (is_row)
            height - padding.top - padding.bottom
        else
            width - padding.left - padding.right;

        const num_children = node.children.len;
        const n: f32 = @floatFromInt(num_children);

        // First pass: sum base sizes and flex values
        var base_sum: f32 = 0;
        var flex_sum: f32 = 0;
        for (node.children) |child_id| {
            const child = self.nodes.items[@intFromEnum(child_id)];
            const margin = child.style.margin;
            const main_margin = if (is_row) margin.left + margin.right else margin.top + margin.bottom;
            base_sum += (if (is_row) child.style.width else child.style.height) + main_margin;
            flex_sum += child.style.flex;
        }

        const main_align = if (is_row) node.style.alignment.x else node.style.alignment.y;
        const uses_space_mode = main_align == .space_between or main_align == .space_around or main_align == .space_evenly;

        // For space_* modes, ignore gap; otherwise use gap
        const gaps = if (uses_space_mode or num_children <= 1)
            0
        else
            (n - 1) * node.style.gap;

        const remaining = main_available - base_sum - gaps;
        const flex_unit = if (flex_sum > 0) remaining / flex_sum else 0;

        // Calculate main_offset and spacing based on alignment
        const main_offset, const spacing = if (flex_sum > 0)
            .{ @as(f32, 0), node.style.gap }
        else if (num_children == 1 and uses_space_mode)
            // Single child with space mode: center it
            .{ (main_available - base_sum) / 2, @as(f32, 0) }
        else switch (main_align) {
            .start => .{ @as(f32, 0), node.style.gap },
            .center => .{ (main_available - base_sum - gaps) / 2, node.style.gap },
            .end => .{ main_available - base_sum - gaps, node.style.gap },
            .space_between => .{ @as(f32, 0), if (n > 1) (main_available - base_sum) / (n - 1) else 0 },
            .space_around => .{ (main_available - base_sum) / n / 2, (main_available - base_sum) / n },
            .space_evenly => .{ (main_available - base_sum) / (n + 1), (main_available - base_sum) / (n + 1) },
        };

        // Cross axis alignment (space_* modes don't apply, treat as start)
        const cross_align = if (is_row) node.style.alignment.y else node.style.alignment.x;

        // Second pass: position and recurse
        var offset: f32 = main_offset;
        for (node.children, 0..) |child_id, i| {
            const child = self.nodes.items[@intFromEnum(child_id)];
            const margin = child.style.margin;
            const base_size = if (is_row) child.style.width else child.style.height;
            const child_main_size = base_size + child.style.flex * flex_unit;
            const child_cross_size = if (is_row) child.style.height else child.style.width;
            const cross_margin = if (is_row) margin.top + margin.bottom else margin.left + margin.right;

            const cross_offset = switch (cross_align) {
                .start, .space_between, .space_around, .space_evenly => if (is_row) margin.top else margin.left,
                .center => (cross_available - child_cross_size - cross_margin) / 2 + if (is_row) margin.top else margin.left,
                .end => cross_available - child_cross_size - if (is_row) margin.bottom else margin.right,
            };

            const main_margin_start = if (is_row) margin.left else margin.top;
            const main_margin_end = if (is_row) margin.right else margin.bottom;

            const child_x = if (is_row) content_x + offset + main_margin_start else content_x + cross_offset;
            const child_y = if (is_row) content_y + cross_offset else content_y + offset + main_margin_start;
            const child_width = if (is_row) child_main_size else child.style.width;
            const child_height = if (is_row) child.style.height else child_main_size;

            self.computeInternal(child_id, child_x, child_y, child_width, child_height);

            offset += child_main_size + main_margin_start + main_margin_end;
            if (i < num_children - 1) {
                offset += spacing;
            }
        }
    }

    pub fn getBox(self: *const Slab, id: NodeId) Box {
        return self.nodes.items[@intFromEnum(id)].box;
    }
};

const Node = struct {
    style: Style,
    children: []const NodeId,
    box: Box,
};

pub const NodeId = enum(u32) { _ };

pub const Box = struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,
};

pub const Style = struct {
    width: f32 = 0,
    height: f32 = 0,
    direction: enum { row, column } = .row,
    gap: f32 = 0,
    padding: Edges = .{},
    margin: Edges = .{},
    flex: f32 = 0,
    alignment: Alignment = .{},
};

pub const Alignment = struct {
    x: AlignMode = .start,
    y: AlignMode = .start,

    pub fn center() Alignment {
        return .{ .x = .center, .y = .center };
    }
};

pub const AlignMode = enum {
    start,
    center,
    end,
    space_between,
    space_around,
    space_evenly,
};

pub const Edges = struct {
    top: f32 = 0,
    right: f32 = 0,
    bottom: f32 = 0,
    left: f32 = 0,

    pub fn all(value: f32) Edges {
        return .{ .top = value, .right = value, .bottom = value, .left = value };
    }

    pub fn x(value: f32) Edges {
        return .{ .left = value, .right = value };
    }

    pub fn y(value: f32) Edges {
        return .{ .top = value, .bottom = value };
    }
};

test "single node" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const node = try slab.createNode(.{ .width = 100, .height = 50 });
    slab.compute(node);

    const box = slab.getBox(node);
    try expectEqual(0, box.x);
    try expectEqual(0, box.y);
    try expectEqual(100, box.width);
    try expectEqual(50, box.height);
}

test "row stacking" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 50, .height = 100 });
    const child2 = try slab.createNode(.{ .width = 75, .height = 100 });
    const child3 = try slab.createNode(.{ .width = 50, .height = 100 });

    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{ child1, child2, child3 });

    slab.compute(root);

    try expectEqual(0, slab.getBox(child1).x);
    try expectEqual(50, slab.getBox(child2).x);
    try expectEqual(125, slab.getBox(child3).x);
}

test "column stacking" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 100, .height = 30 });
    const child2 = try slab.createNode(.{ .width = 100, .height = 50 });

    const root = try slab.createNode(.{ .width = 100, .height = 200, .direction = .column });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(0, slab.getBox(child1).y);
    try expectEqual(30, slab.getBox(child2).y);
}

test "row gap" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 50, .height = 100 });
    const child2 = try slab.createNode(.{ .width = 50, .height = 100 });
    const child3 = try slab.createNode(.{ .width = 50, .height = 100 });

    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row, .gap = 10 });
    try slab.setChildren(root, &.{ child1, child2, child3 });

    slab.compute(root);

    try expectEqual(0, slab.getBox(child1).x);
    try expectEqual(60, slab.getBox(child2).x);
    try expectEqual(120, slab.getBox(child3).x);
}

test "column gap" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 100, .height = 30 });
    const child2 = try slab.createNode(.{ .width = 100, .height = 30 });

    const root = try slab.createNode(.{ .width = 100, .height = 200, .direction = .column, .gap = 20 });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(0, slab.getBox(child1).y);
    try expectEqual(50, slab.getBox(child2).y);
}

test "uniform padding" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{ .width = 100, .height = 100, .padding = Edges.all(10) });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(10, slab.getBox(child).x);
    try expectEqual(10, slab.getBox(child).y);
}

test "asymmetric padding" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 100,
        .height = 100,
        .padding = .{ .left = 20, .top = 5 },
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(20, slab.getBox(child).x);
    try expectEqual(5, slab.getBox(child).y);
}

test "flex single child fills space" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .flex = 1 });
    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(200, slab.getBox(child).width);
}

test "flex equal distribution" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .flex = 1 });
    const child2 = try slab.createNode(.{ .flex = 1 });
    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(100, slab.getBox(child1).width);
    try expectEqual(100, slab.getBox(child2).width);
}

test "flex proportional distribution" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .flex = 1 });
    const child2 = try slab.createNode(.{ .flex = 2 });
    const root = try slab.createNode(.{ .width = 300, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(100, slab.getBox(child1).width);
    try expectEqual(200, slab.getBox(child2).width);
}

test "flex with fixed children" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // Fixed 50px + flex fills remaining 250px
    const fixed = try slab.createNode(.{ .width = 50, .height = 100 });
    const flexible = try slab.createNode(.{ .flex = 1 });
    const root = try slab.createNode(.{ .width = 300, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{ fixed, flexible });

    slab.compute(root);

    try expectEqual(50, slab.getBox(fixed).width);
    try expectEqual(250, slab.getBox(flexible).width);
    try expectEqual(50, slab.getBox(flexible).x);
}

test "alignment center main axis" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 50px child in 200px container, centered on x (main axis for row)
    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 200,
        .height = 100,
        .direction = .row,
        .alignment = .{ .x = .center },
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(75, slab.getBox(child).x);
}

test "alignment end main axis" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 200,
        .height = 100,
        .direction = .row,
        .alignment = .{ .x = .end },
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(150, slab.getBox(child).x);
}

test "alignment center cross axis" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 50px tall child in 100px tall container, centered on y (cross axis for row)
    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 200,
        .height = 100,
        .direction = .row,
        .alignment = .{ .y = .center },
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(25, slab.getBox(child).y);
}

test "alignment center both axes" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 200,
        .height = 100,
        .direction = .row,
        .alignment = Alignment.center(),
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(75, slab.getBox(child).x);
    try expectEqual(25, slab.getBox(child).y);
}

test "space_between" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 3 children of 50px each = 150px, container = 300px, remaining = 150px
    // space_between: 150 / 2 = 75px between each
    const child1 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child2 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child3 = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 300,
        .height = 100,
        .direction = .row,
        .alignment = .{ .x = .space_between },
    });
    try slab.setChildren(root, &.{ child1, child2, child3 });

    slab.compute(root);

    try expectEqual(0, slab.getBox(child1).x);
    try expectEqual(125, slab.getBox(child2).x);
    try expectEqual(250, slab.getBox(child3).x);
}

test "space_around" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 3 children of 50px each = 150px, container = 300px, remaining = 150px
    // space_around: 150 / 3 = 50px per child, edges get half = 25px
    const child1 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child2 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child3 = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 300,
        .height = 100,
        .direction = .row,
        .alignment = .{ .x = .space_around },
    });
    try slab.setChildren(root, &.{ child1, child2, child3 });

    slab.compute(root);

    try expectEqual(25, slab.getBox(child1).x);
    try expectEqual(125, slab.getBox(child2).x);
    try expectEqual(225, slab.getBox(child3).x);
}

test "space_evenly" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 3 children of 50px each = 150px, container = 300px, remaining = 150px
    // space_evenly: 150 / 4 = 37.5px everywhere
    const child1 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child2 = try slab.createNode(.{ .width = 50, .height = 50 });
    const child3 = try slab.createNode(.{ .width = 50, .height = 50 });
    const root = try slab.createNode(.{
        .width = 300,
        .height = 100,
        .direction = .row,
        .alignment = .{ .x = .space_evenly },
    });
    try slab.setChildren(root, &.{ child1, child2, child3 });

    slab.compute(root);

    try expectEqual(37.5, slab.getBox(child1).x);
    try expectEqual(125, slab.getBox(child2).x);
    try expectEqual(212.5, slab.getBox(child3).x);
}

test "margin row" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 50, .height = 50, .margin = .{ .left = 10 } });
    const child2 = try slab.createNode(.{ .width = 50, .height = 50, .margin = .{ .left = 20 } });
    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(10, slab.getBox(child1).x);
    try expectEqual(80, slab.getBox(child2).x);
}

test "margin column" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child1 = try slab.createNode(.{ .width = 50, .height = 50, .margin = .{ .top = 10 } });
    const child2 = try slab.createNode(.{ .width = 50, .height = 50, .margin = .{ .top = 20 } });
    const root = try slab.createNode(.{ .width = 100, .height = 200, .direction = .column });
    try slab.setChildren(root, &.{ child1, child2 });

    slab.compute(root);

    try expectEqual(10, slab.getBox(child1).y);
    try expectEqual(80, slab.getBox(child2).y);
}

test "margin uniform" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50, .margin = Edges.all(10) });
    const root = try slab.createNode(.{ .width = 200, .height = 100, .direction = .row });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(10, slab.getBox(child).x);
    try expectEqual(10, slab.getBox(child).y);
}

test "margin with cross axis center" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // 50px child with 10px top/bottom margin in 100px tall container
    // cross space = 100 - 50 - 20 = 30px, centered = 15px + 10px margin = 25px
    const child = try slab.createNode(.{ .width = 50, .height = 50, .margin = Edges.y(10) });
    const root = try slab.createNode(.{
        .width = 200,
        .height = 100,
        .direction = .row,
        .alignment = .{ .y = .center },
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    try expectEqual(25, slab.getBox(child).y);
}

test "nested layout" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    // Sidebar with two stacked items
    const sidebar_item1 = try slab.createNode(.{ .width = 100, .height = 50 });
    const sidebar_item2 = try slab.createNode(.{ .width = 100, .height = 50 });
    const sidebar = try slab.createNode(.{ .width = 100, .height = 200, .direction = .column });
    try slab.setChildren(sidebar, &.{ sidebar_item1, sidebar_item2 });

    // Content area
    const content = try slab.createNode(.{ .width = 200, .height = 200 });

    // Root row with sidebar + content
    const root = try slab.createNode(.{ .width = 300, .height = 200, .direction = .row });
    try slab.setChildren(root, &.{ sidebar, content });

    slab.compute(root);

    // Sidebar at x=0
    try expectEqual(0, slab.getBox(sidebar).x);
    // Content at x=100 (after sidebar)
    try expectEqual(100, slab.getBox(content).x);
    // Sidebar items positioned within sidebar
    try expectEqual(0, slab.getBox(sidebar_item1).x);
    try expectEqual(0, slab.getBox(sidebar_item1).y);
    try expectEqual(0, slab.getBox(sidebar_item2).x);
    try expectEqual(50, slab.getBox(sidebar_item2).y);
}

test "flex column" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const header = try slab.createNode(.{ .width = 100, .height = 50 });
    const content = try slab.createNode(.{ .width = 100, .flex = 1 });
    const footer = try slab.createNode(.{ .width = 100, .height = 30 });
    const root = try slab.createNode(.{ .width = 100, .height = 200, .direction = .column });
    try slab.setChildren(root, &.{ header, content, footer });

    slab.compute(root);

    try expectEqual(50, slab.getBox(header).height);
    try expectEqual(120, slab.getBox(content).height);
    try expectEqual(30, slab.getBox(footer).height);
    try expectEqual(50, slab.getBox(content).y);
    try expectEqual(170, slab.getBox(footer).y);
}

test "padding and margin combined" {
    var slab = Slab.init(std.testing.allocator);
    defer slab.deinit();

    const child = try slab.createNode(.{ .width = 50, .height = 50, .margin = Edges.all(5) });
    const root = try slab.createNode(.{
        .width = 100,
        .height = 100,
        .padding = Edges.all(10),
    });
    try slab.setChildren(root, &.{child});

    slab.compute(root);

    // padding 10 + margin 5 = 15
    try expectEqual(15, slab.getBox(child).x);
    try expectEqual(15, slab.getBox(child).y);
}
