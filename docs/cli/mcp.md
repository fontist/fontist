# fontist mcp

Expose deterministic Fontist font workflows to agents through the [Model Context Protocol](https://modelcontextprotocol.io/) (MCP). The server runs over stdio, is entirely non-interactive, and writes only canonical JSON-RPC messages to stdout.

## Syntax

```sh
fontist mcp [--license-policy any|open]
fontist mcp serve [--license-policy any|open]
fontist mcp call TOOL [--params JSON] [--license-policy any|open]
```

With no subcommand, `fontist mcp` starts the stdio server.

## Options

| Option | Description |
|--------|-------------|
| `--license-policy any\|open` | `any` (default): every formula is installable, with explicit `accept_licenses` consent required for formulas that need license acceptance. `open`: only open-licensed formulas may be installed. |
| `--params JSON` | (`call` only) JSON object of tool arguments. Defaults to `{}`. |

## Protocol

Transport is MCP stdio: newline-delimited JSON-RPC 2.0 messages on stdin, one canonical JSON response line per request on stdout. Blank lines are ignored, notifications (`notifications/initialized`, etc.) produce no response, and tool output never reaches stdout.

| Method | Behaviour |
|--------|-----------|
| `initialize` | Returns `protocolVersion`, `capabilities.tools`, `serverInfo` and usage `instructions`. Supported protocol versions: `2024-11-05`, `2025-03-26`, `2025-06-18` (default when a client asks for an unsupported version). |
| `notifications/initialized` | Accepted, no response. |
| `ping` | Returns `{}`. |
| `tools/list` | Returns the five tools with JSON Schema `inputSchema` and MCP `annotations`. |
| `tools/call` | Runs one tool. Unknown tools and argument-schema violations are JSON-RPC errors (`-32602`); execution failures are returned in the result with `isError: true`. |

Protocol errors use standard JSON-RPC codes: `-32700` parse error, `-32600` invalid request, `-32601` method not found, `-32602` invalid params, `-32603` internal error.

Each tool result carries both:

- `content`: one text entry holding canonical JSON of the structured result;
- `structuredContent`: the same JSON object;
- `isError`: `false`, or `true` with `structuredContent.error = {code, message, details?}`.

JSON is canonical: object keys are sorted recursively, arrays are deterministically ordered, and no timestamps, timings or random identifiers appear in results.

## Tools

| Tool | Arguments | Behaviour |
|------|-----------|-----------|
| `search_fonts` | `query` (substring), `format`, `variable`, `axes`, `license`, `limit` (1-500, default 50) | Searches the formula index and returns sorted formula summaries: `key`, `name`, `fonts`, `formats`, `axes`, `variable`, `license`, `license_type`, `restricted`. Read-only. |
| `install_font` | `name` (required), `accept_licenses`, `license`, `format`, `location` (`fontist`\|`user`\|`system`), `allow_restricted` | Installs a font non-interactively and returns `name`, sorted `paths`, `license_policy`, `license_accepted`. |
| `validate_fonts` | `paths` (optional array) | Validates font files; without paths, validates fonts installed in the fontist library. Returns `total`, `valid`, `invalid` and per-file results without timing fields. |
| `subset_font` | `source` (required), `unicodes`, `text`, `output` | Subsets a font with Fontisan's `web` profile. Output defaults to `SOURCE-subset.EXT`. Returns `source`, `output`, `bytes`, `sha256`. |
| `instance_font` | `source` (required), `coordinates` (required: `{"wght": 300}` or `"wght=300"`), `output` | Writes a static instance of a variable font. Output defaults to the font name with the axis values. Returns `source`, `output`, `coordinates`, `bytes`, `sha256`. |

### License consent and policy

`install_font` never prompts. Two checks protect licensing:

1. **Consent.** A formula that requires license acceptance fails with error code `license_required` unless the call passes `accept_licenses: true`. The error's `details.formulas` lists each matching formula's `license`, `license_type` and `restricted` flag, so the agent can show the terms to the user and retry with consent.
2. **Policy.** With `--license-policy open`, only open-licensed formulas are selected. Without an explicit `license` argument the server applies the `open` license selector; with one, every formula that selector can reach must be open-licensed, otherwise the call fails with `license_policy_denied` and `details.available`. The `license` argument accepts `open`, `proprietary`, or an SPDX identifier such as `OFL-1.1`.

## Stable error codes

Tool execution failures return `structuredContent.error.code`:

| Code | Meaning | `fontist mcp call` exit status |
|------|---------|--------------------------------|
| `invalid_arguments` | Arguments do not match the tool's schema | 1 |
| `unknown_tool` | No such tool | 1 |
| `license_required` | Formula needs `accept_licenses: true` | 4 |
| `license_denied` | Consent was given but licensing was refused | 4 |
| `license_policy_denied` | The server's `open` policy forbids this formula | 4 |
| `license_not_available` | No formula matches the requested `license` | 13 |
| `formula_not_found` | Formula not found | 13 |
| `missing_font` | Font is missing | 3 |
| `unsupported_font` | Font is not supported | 2 |
| `source_not_found` | Input font file does not exist | 1 |
| `instance_failed` | Variable-font axis/range error | 1 |
| `operation_failed` | Any other conversion, validation or install failure | 1 |

`fontist mcp call` prints one canonical JSON envelope and exits with the status above:

```json
{
  "ok": true,
  "tool": "search_fonts",
  "result": {
    "count": 1,
    "fonts": [
      {
        "key": "google/space_mono",
        "name": "space_mono",
        "fonts": ["Space Mono"],
        "license": "open (OFL-1.1-no-RFN)",
        "license_type": "open"
      }
    ],
    "total": 1
  }
}
```

On failure it prints `{"ok": false, "tool": "...", "error": {"code": "...", "message": "..."}}`.

## Examples

### Stdio session

```sh
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"demo","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  | fontist mcp
```

### One-shot tool calls

```sh
fontist mcp call search_fonts --params '{"query":"Space Mono"}'
fontist mcp call install_font --params '{"name":"Space Mono","accept_licenses":true}'
fontist mcp call validate_fonts --params '{"paths":["Lato-Regular.ttf"]}'
fontist mcp call subset_font --params '{"source":"Lato-Regular.ttf","unicodes":"U+0020-007E"}'
fontist mcp call instance_font --params '{"source":"Roboto[wght].ttf","coordinates":{"wght":300}}'
```

### Agent configuration

An MCP client that launches stdio servers can register Fontist with:

```json
{
  "mcpServers": {
    "fontist": {
      "command": "fontist",
      "args": ["mcp"]
    }
  }
}
```

### Example client

`examples/mcp/client.rb` is a complete stdio client: it performs the initialize handshake, lists tools, or calls one tool and prints its result.

```sh
ruby examples/mcp/client.rb
ruby examples/mcp/client.rb search_fonts '{"query":"Space Mono"}'
ruby examples/mcp/client.rb subset_font '{"source":"Lato-Regular.ttf","text":"Hi"}'
```

Set `FONTIST_MCP_COMMAND` (for example `bundle exec ruby exe/fontist mcp`) to run the server from a checkout.

## Related Commands

- [fontist install](/cli/install) - Install fonts
- [fontist convert](/cli/convert) - Convert, subset or instance font files
- [fontist css](/cli/css) - Generate Google Fonts CSS or self-hosted CSS
