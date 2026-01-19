# Design

This is a flexbox-inspired layout library. It takes inspiration from libraries like Yoga or Taffy.

## API Design

Handle-based store (Taffy-style) rather than pointer-based tree (Yoga-style):

- `Slab` struct owns all nodes in a flat array
- `createNode` returns a `NodeId` handle (opaque u32)
- Users store handles in their own widget structs
- Query layout results by handle: `ui.getBox(node_id)`

### Deferred: appendChild

Currently only `setChildren` (replace all children at once). Appending children one-by-one would require either:

- Storing children as ArrayList (more memory per node)
- Reallocating slice on each append (O(n) per append)

Since trees are typically built once then computed, this can wait until there's a real need. The change would be internal - public API would only grow, not break.

### Deferred: Measure function

Yoga and Taffy support measure functions for leaf nodes (typically text) to report their intrinsic size. This adds complexity:

- Callback signature: what parameters? Just return size, or receive constraints?
- Context passing: measure functions need access to user data (font, text content)
- Constraint modes: text wrapping means width affects height, requiring multiple measure passes

For simple UIs, users can measure content themselves before creating nodes:

1. Measure text with your font → get size
2. Create node with explicit width/height
3. Handle wrapping yourself if needed

This keeps the layout library focused on arranging boxes. If a genuine need for layout-driven measurement emerges, the API can be extended.

## Architecture

Two-pass layout:

1. Bottom-up — resolve sizes (explicit sizes on leaves, propagating up through containers)
2. Top-down — distribute flex space, compute final positions

## Tasks

### Core

- [x] Fixed sizes and stacking (row/column)
- [x] Padding
- [x] Gap
- [x] Flex grow/shrink (unified as `flex`)
- [x] Alignment (x/y with start/center/end)
- [x] More alignment modes (space_between, space_around, space_evenly)
- [x] Margin

### Optional

- [ ] Absolute positioning
- [ ] Min/max constraints (needs redistribution logic, not just clamping)
- [ ] Stretch alignment mode
- [ ] Percentage dimensions
- [ ] Aspect ratio

## Non-goals

- Flex wrap / multi-line
- Writing modes (RTL, vertical text)
- CSS spec compliance
- `order` property
- `align-content` (multi-line cross axis)

## References

- W3C Flexbox spec (section 9): https://www.w3.org/TR/css-flexbox-1/#layout-algorithm
- Yoga: https://www.yogalayout.dev
- Taffy (Rust): https://github.com/DioxusLabs/taffy
