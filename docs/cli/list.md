# fontist list

List installation status of fonts available in Fontist.

## Syntax

```sh
fontist list [FONT] [options]
```

## Arguments

| Name | Required | Description |
|------|----------|-------------|
| `FONT` | No | Optional font name to filter results |

## Options

| Option | Type | Description |
|--------|------|-------------|
| `--license TYPE` | string | Only formulas matching this license: `open`, `proprietary`, or an SPDX identifier |
| `--details` | boolean | Show license, version, size and restriction details per formula |

## Examples

```sh
# List all fonts and their installation status
fontist list

# Check status of a specific font
fontist list "Fira Mono"

# Show license, version and size details
fontist list "Garamond" --details

# List only open-licensed formulas
fontist list "Garamond" --license open
```

## Output Format

The list shows:
- Formula name
- Font name
- Style type (Regular, Bold, Italic, etc.)
- Installation status (installed/not installed)
- Manual flag (if font requires manual installation)

## Related Commands

- [fontist install](/cli/install) - Install fonts
- [fontist status](/cli/status) - Show installed font paths
