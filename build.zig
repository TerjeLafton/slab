const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const slab_mod = b.addModule("slab", .{
        .root_source_file = b.path("src/slab.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/slab.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.addTest(.{
        .root_module = test_mod,
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    const example_mod = b.createModule(.{
        .root_source_file = b.path("examples/basic.zig"),
        .target = target,
        .optimize = optimize,
    });
    example_mod.addImport("slab", slab_mod);
    const example = b.addExecutable(.{
        .name = "example",
        .root_module = example_mod,
    });
    const run_example = b.addRunArtifact(example);
    const example_step = b.step("example", "Run basic example");
    example_step.dependOn(&run_example.step);
}
