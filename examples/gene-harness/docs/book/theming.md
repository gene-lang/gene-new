# Themes and appearance

This chapter says what a theme author and a plugin author must know about how the Harness web UI looks: how to contribute a theme, which tokens it sets, how light and dark mode, fonts and icons work, how a browser chooses its appearance, and how plugin content follows the active theme. After it you can add a theme, make a plugin's UI follow any theme, and read the error when a theme is refused.

The host owns the names (token roles, the icon vocabulary, the shell regions, the cascade layers) and a theme supplies the values. Every visual value in host CSS is a theme token, so a plugin that reads the same tokens follows the theme with no CSS of its own. Two themes are built in: `default`, the root of every `extends` chain, and `minimal`, which extends it. Both ship with the host and work with every plugin disabled.

## Contribute a theme

A plugin adds a theme with a row in the `themes` registry:

```gene
(host .PluginHost:contribute "themes"
  {^name "paper" ^title "Paper" ^extends "default"
   ^tokens {^shared {^radius_surface "6px" ^font_display "\"Iowan Old Style\", serif"}
            ^light {^surface "#fbfaf7" ^ink "#22201c"}
            ^dark {^surface "#1a1916" ^ink "#ece8e1"}}
   ^style (css (rule ".card_header" (decl background "var(--surface-alt)")))})
```

| Field | Meaning |
| --- | --- |
| `name` | Lowercase letter first, then lowercase letters, digits, `_` and `-`, at most 80 characters. `light`, `dark`, `default` and `minimal` are reserved. |
| `title`, `doc` | Text shown in the theme picker. |
| `extends` | The theme that fills in what this one leaves unset; `default` when omitted. |
| `tokens` | `{^shared {...} ^light {...} ^dark {...}}` with snake_case keys and CSS string values. |
| `fonts`, `icons` | See [Fonts](theming.md#fonts) and [Icons](theming.md#icons). |
| `style` | Optional `$css` node data for what tokens cannot express. It applies to the whole page, after the parent's style. |

A theme states only what it changes. A token resolves from the theme first, then along the `extends` chain to `default`. A child's `shared` value wins over its parent's `light` or `dark` value, and the child's own `light` or `dark` map wins over its `shared` one. A browser that chose a plugin theme renders `default` while the plugin is disabled or removed, and keeps the saved choice.

> **Watch out:** the row is checked for shape only. Contrast and readability are the author's job. The built-in themes keep text at 4.5:1, `edge` and `focus` at 3:1 and each `series-N` at 3:1 against `surface`, in both modes. The built-in `theme` view (the specimen) shows every token and shared class in both modes and compares any two installed themes.

## Tokens

A token is a CSS custom property named `--<group>-<role>[-<variant>]`. Theme maps write snake_case keys (`^radius_surface`) and the generator turns `_` into `-`. Host rules and plugin CSS read **roles**, never palette steps or literals, so a theme can change any decision without touching a rule.

| Group | Tokens |
| --- | --- |
| Color | `surface`, `surface-alt`, `surface-raised`, `soft`, `selected`, `line` (dividers), `edge` (control borders), `ink`, `muted`, `accent`, `action`, `action-hover`, `action-ink`, `focus`, `link-color`, `link-decoration`, `scrim` |
| Status | `danger`, `success`, `warning`, `info`, each with a `-surface` tint |
| Data | `series-1` to `series-8` (charts, legends); `syntax-string`, `-number`, `-keyword`, `-callable`, `-type` |
| Type | `font-sans`, `font-mono`, `font-display`; `text-2xs`, `-xs`, `-sm`, `-md`, `-lg`, `-xl`, `-2xl`, `-display`; `font`-shorthand roles `type-body`, `-ui`, `-small`, `-label`, `-title`, `-heading-1` to `-3`, `-display`, `-code`; `weight-regular`, `-medium`, `-bold` |
| Space | `space-1` to `-6`, `-8`, `-10`, `-12`; `gutter`, `stack-gap`, `inline-gap`, `inset-control`, `inset-field`, `inset-surface` |
| Shape | `radius-control`, `-field`, `-surface`, `-row`, `-chip`, `-message`; `border-width`, `border-width-strong`, `rule-width`; `focus-width`, `focus-offset` |
| Depth, motion | `shadow-raised`, `shadow-overlay`; `layer-raised`, `-sticky`, `-overlay`, `-drawer`, `-menu`, `-dialog`, `-toast`; `duration-fast`, `duration-base`, `ease-standard` |
| Layout | `sidebar-width`, `content-width`, `topbar-height`, `drawer-width`, `drawer-width-wide`, `menu-width`, `panel-min`, `main-min`, `control-height`, `touch-target`, `icon-size`, `-sm`, `-lg` |
| Component hooks | `message-user-surface`, `sidebar-surface`, `field-surface`, `code-surface`, `notice-surface`, each falling back to a role |

A theme may set tokens outside this list for its own rules.

- **Density.** A theme states base lengths (`^space_4 "1rem"`); the generator declares each space step and `control-height` as `calc(<base> * var(--density))`. The compact preference sets `--density` to `.8`.
- **Layout sizes.** `sidebar_width`, `panel_min` and `main_min` must be plain `rem` lengths, because the generator adds them to compute the shell's `narrow` breakpoint.
- **Derived values.** Unless a theme sets them, each `syntax-*` color is mixed from a hue and `ink`, the select chevron is the theme's `chevron-down` icon in `muted`, and `color-scheme` follows the mode.
- **Preferences win.** Reduced motion, forced colors, density, text size and content width are `!important` rules in the first cascade layer, so no theme value or plugin rule overrides them.

## Light and dark

Every theme supplies both palettes as `^light` and `^dark` next to `^shared`. The default mode is `light`; the operating-system preference is ignored.

The page renders `<html id="harness_document" data-mode="..." data-theme="...">`: `data-mode` is the light or dark mode and `data-theme` is the rendered theme. The generator also emits each palette for any element that carries `data-mode="light"` or `data-mode="dark"`, so a subtree can force a mode. In a component tree that is `^mode "dark"` ([Web components](web_components.md)).

## Fonts

A theme brings its own typefaces in `fonts`:

```gene
^fonts [{^family "Inter" ^src ($web/font font_path) ^weight "100 900" ^style "normal"}]
^tokens {^shared {^font_sans "Inter, -apple-system, \"Segoe UI\", sans-serif"}}
```

`src` is an `https:` URL, or the URL that `$web/font` returns for a WOFF2, WOFF, TTF or OTF file. A plugin theme calls `$web/font` while it builds its descriptor (in `init`); the host publishes the bytes under a content-addressed URL with a long cache lifetime, so the font works offline. Other keys are `stretch`, `display` (default `swap`), `size_adjust`, `ascent_override`, `descent_override` and `line_gap_override`. A child inherits its parent's entries. The page preloads the normal-style face that `font-sans` lists first. Keep a system stack after the web face in every family token.

> **Watch out:** a relative path or an `http:` URL fails with `Theme fonts need a family and an HTTPS URL or a URL prepared by $web/font.`, and a missing or non-font file given to `$web/font` fails with `web/font expects a WOFF2, WOFF, TTF or OTF file`.

## Icons

Host markup names icons from a fixed vocabulary: `add`, `close`, `menu`, `more`, `send`, `stop`, `copy`, `search`, `settings`, `notifications`, `light`, `dark`, `chevron-down`, `chevron-right`, `arrow-down`, `check`, `success`, `warning`, `error`, `info`, `external`, `attachment`, `microphone`, `pin`, `edit`, `retry`, `delete`, `sidebar`, `plugin`, `trigger`. A theme's `icons` map gives each name a one-color SVG on a 24×24 view box, and a name it omits is inherited. The browser paints each icon as a mask in the current text color, so icons follow hover and disabled states and a theme switch changes only CSS.

A plugin adds a name with an `icons` row; a theme can redraw it by defining the same name:

```gene
(host .PluginHost:contribute "icons"
  {^name "board-lane" ^svg "<svg viewBox=\"0 0 24 24\"><path d=\"M4 6h16\"/></svg>"})
```

The name is kebab-case, the drawing is at most 64 KiB and must fit the inert SVG subset that workspace images use ([Web components](web_components.md)). A component draws it with `(icon ^name "board-lane")`.

## Appearance preferences

Each browser keeps its own appearance in five preferences:

| Preference | Values | Default |
| --- | --- | --- |
| `theme` | An installed theme name | `default` |
| `mode` | `light`, `dark` | `light` |
| `density` | `comfortable`, `compact` | `comfortable` |
| `text_size` | `small`, `default`, `large`, `larger` (root size 90%, 100%, 112.5%, 125%) | `default` |
| `content_width` | `narrow`, `default`, `wide`, `full` | `default` |

They live in the cookie `gene_harness_appearance`, whose name has no port, so one choice follows the browser across every local workspace. The server renders the first paint from it, so there is no flash. The cookie holds the **saved** choice and each host resolves it into what it **renders**: a theme not installed on this host renders `default` while the saved name stays, so the choice returns wherever the theme is installed. The safe UI (`?ui=default`) and the recovery server offer built-in themes only.

```text
/theme                  report saved and rendered appearance, and the installed themes
/theme dark             set the mode (also light)
/theme paper            set the theme
```

```gene
(set_appearance {^mode "dark"})   # ask every connected browser to change
(workspace .appearance)           # per connected tab: its saved and rendered values
(workspace .theme_tokens)         # the tokens plugins declare
```

`set_appearance` fails with `Invalid appearance preference mode.` for a bad value and `Appearance must be a map of preferences.` for a non-map. Browsers write their own cookie through `GET` and `POST /api/v9/appearance`; Settings → Appearance and the host-bar mode toggle use it. A POST merges the fields it carries into the saved choice and announces a change only when a saved value differs.

## Style plugin content

Read role tokens in plugin CSS and the content follows the theme in both modes, with no dark-mode block and no literal colors:

```text
.spotlight-dialog { background: var(--surface-raised); color: var(--ink);
  border: var(--border-width) solid var(--edge); border-radius: var(--radius-surface);
  box-shadow: var(--shadow-overlay); z-index: var(--layer-dialog); }
```

Prefer roles first, then the shared `web_*` classes ([Web components](web_components.md)). To let a theme restyle your own structure, declare component tokens on the `web_components` row and read each with a role fallback:

```gene
^tokens [{^name "board-lane-surface" ^fallback "var(--soft)" ^doc "Lane background."}]
```

```text
.lane { background: var(--board-lane-surface, var(--soft)); }
```

Never declare the property on your own element: that declaration would shadow the value a theme sets on `:root`. Name tokens `<plugin id>-<part>-<property>` in lowercase letters, digits and `-`, unique within the row; otherwise the row fails with `component tokens need unique names and CSS fallbacks`. Themes and `ui_configure ^tokens` can then set them, and `(workspace .theme_tokens)` lists each declaration (`component`, `owner`, `name`, `fallback`, `doc`). As a last resort a theme's `style` can target the stable hook `[data-component="board"]`.

`ui_configure ^tokens` overrides tokens for one plugin's views, per mode:

```gene
(ui_configure {^^enabled ^layout "panel" ^panel "project_board"
  ^tokens {^light {^accent "#335577"} ^dark {^accent "#9db4d6"}}})
```

A color role takes a six-digit hex color and a token the plugin declared takes any CSS value. [UI](ui.md) covers the rest of `ui_configure`.

> **Watch out:** `ui_configure` refuses a flat map (`Theme overrides require light/dark mode maps.`), a non-hex color (`Theme colors must be six-digit hex colors.`), and a key that is neither a color role nor a declared token (`Unknown theme token nope.`).

The host stylesheet uses the cascade layers `preferences, reset, base, shell, components, content, utilities`. A theme's stylesheet and every plugin `<style>` are unlayered, so a theme beats host rules and a later plugin rule beats both. Host defaults for supported elements sit in `content`, so any plugin rule wins.

## Responsive helpers

`src/public/web_style.gene` belongs to the plugin SDK:

```gene
(import shell_css compact_query ^from "src/public/web_style.gene")
(let style (shell_css "
.panel { padding: var(--space-6); }
@compact { .panel { padding: var(--space-2); } }
"))
```

- `shell_css text` replaces each `@compact` marker with the container query `@container shell (width < 47.5rem)`.
- `compact_query` is that condition, `"shell (width < 47.5rem)"`, for a structured `$css` `container` node.
- `narrow_minimum` is `56.25`, the smallest `narrow` breakpoint in `rem`.

The shell has two breakpoints, measured in `rem` against the root font size so they follow the text-size preference: `compact` (`47.5rem`) and `narrow`, the larger of `56.25rem` and `sidebar-width + panel-min + main-min` of the active theme. Let components adapt without queries (wrapping flex, `repeat(auto-fit, minmax(...))`), and otherwise query the named region container: `main` (the conversation), `view`, `sidebar` or `drawer`. Slot wrappers are not containers. Plugin authors get three documented steps, `30rem`, `48rem` and `64rem`:

```gene
(css
  (rule ".sheet_grid" (decl grid_template_columns "12rem repeat(6, 1fr)"))
  (container "view (max-width: 30rem)"
    (rule ".sheet_grid" (decl grid_template_columns "1fr"))))
```

## Validation errors

A theme row that breaks a rule fails its contribution with a `ThemeError`:

| Cause | Message |
| --- | --- |
| Bad or reserved `name` | `A theme requires a unique name; built-in and mode names are reserved.` |
| `title` or `doc` not text | `Theme title must be text.` |
| `extends` not a string | `Theme extends must name a theme.` |
| `tokens` key besides `shared`, `light`, `dark` | `Theme tokens require shared/light/dark maps.` |
| A token group that is not a map | `Theme tokens must be maps.` |
| Bad token name or non-string value | `Theme tokens require valid names and CSS strings.` |
| `sidebar_width`, `panel_min` or `main_min` not in `rem` | `Theme column sizes must be plain rem lengths.` |
| `fonts` not a list | `Theme fonts must be a list.` |
| Font without `family`, or a `src` that is neither `https:` nor `$web/font` output | `Theme fonts need a family and an HTTPS URL or a URL prepared by $web/font.` |
| Bad icon name | `An icon requires a kebab-case name.` |

An icon drawing outside the safe SVG subset raises `WorkspaceImageError` with `Workspace image is unavailable or invalid.`, and a `style` that is not `$css` node data raises `css/render expects CSS node data`. At render time an unknown parent or a cycle raises `Unknown theme NAME` or `Theme inheritance cycle: NAME`, and the browser falls back to `default`.

`tests/unit/web/theme_spec.gene` lints host code and the two built-in themes (no color literal outside `src/web/themes/`, token-only host CSS values, named breakpoints, contrast floors); it never restricts plugin themes.
