# motion-tools.nvim

Labeled jumps, syntax selections and native search navigation.

## Features

- Jump to literal matches, line starts and syntax nodes.
- Navigate diagnostics, lists, buffers and structural boundaries.
- Use native search feedback and programmable text-object APIs.

## Requirements

Neovim **0.11+**. No required plugin dependencies. Syntax selections and text objects need the buffer language parser.

## Installation

With lazy.nvim:

```lua
{
  "Jacky-Lzx/motion-tools.nvim",
  main = "motion_tools",
  opts = { mappings = true },
}
```

Or put this repository and its required dependencies on `runtimepath`, then call:

```lua
require("motion_tools").setup({ mappings = true })
```

## Usage

```vim
:lua require("motion_tools").jump()
```

`mappings = true` opts into the documented preset. Omit it to bind the public API
yourself. Existing mappings are preserved.

## Documentation

- [Complete reference](doc/motion-tools.txt) — `:help motion-tools`.
- [Workflow and integration guide](doc/guide.md).
- Diagnose availability with `:checkhealth motion_tools`.

## Development

Run from the repository root:

```sh
python3 tests/run.py unit --filter docs
python3 tests/run.py default
```

See [the test workflow](tests/README.md) for dependencies, optional suites and
retained failure evidence. Local development overrides belong in your package
manager configuration; public installation uses the repository above.

[License](LICENSE).
