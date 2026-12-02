# Theming: making PlateScout match your website

Every colour, corner radius and typeface in the app comes from one file:
**`Sources/PlateScout/Theme/Theme.swift`**. No view hard-codes a colour, except the licence plate itself, which always looks like a real Swedish plate.

## Built-in options (no code)

*Settings › Appearance*:

- **Theme preset:** Noir (editorial black with hairline rules, the default), Studio (neutral monochrome), Midnight (blue), Paper (warm), Nordic (teal), Signal (yellow).
- **Mode:** System, Light or Dark.
- **Accent colour:** the colour wheel in the top bar (or picker/hex in Settings), e.g. `#FF4F00`. It drives the wordmark, icons, highlights and background glow. Text on accent buttons switches between black and white automatically.
- **Typeface:** Standard (SF Pro), Rounded, Monospaced or Serif.
- **Corner radius:** 0–28 pt. Small elements use 60% of it.
- **Compact layout:** less padding and slightly smaller type.

## Matching a website exactly

1. Collect your site's tokens, usually CSS custom properties such as:

   ```css
   :root {
     --bg: #fafafa; --surface: #ffffff; --surface-2: #f4f4f5; --border: #e4e4e7;
     --text: #09090b; --muted: #71717a; --accent: #18181b; --on-accent: #ffffff;
   }
   @media (prefers-color-scheme: dark) {
     :root { --bg: #0a0a0b; --surface: #141416; /* ... */ }
   }
   ```

2. Put them in the `noir` case (the default) or `studio` case of `ThemePreset.palette` (each token is a `(light, dark)` pair):

   ```swift
   case .studio:
       return Palette(background: ("#FAFAFA", "#0A0A0B"),   // --bg
                      surface: ("#FFFFFF", "#141416"),      // cards
                      surfaceRaised: ("#F4F4F5", "#1C1C1F"),// inputs, hovered rows
                      border: ("#E4E4E7", "#27272A"),       // 1px hairlines
                      text: ("#09090B", "#FAFAFA"),
                      textMuted: ("#71717A", "#A1A1AA"),
                      accent: ("#18181B", "#FAFAFA"),       // primary buttons, highlights
                      accentText: ("#FFFFFF", "#09090B"))   // text on accent
   ```

   To keep the built-in presets, add a new case instead (e.g. `case brand`) with a `label`. It shows up in the picker automatically.

3. Match the shape and type:
   - `Preferences.cornerRadius` (default `14`) ≈ your site's `border-radius` for cards.
   - `Preferences.fontStyle`: pick `.rounded` / `.serif` / `.monospaced` to match. To use a custom font, change `Theme.font(_:_:)` to `Font.custom("YourFont", size: …)` and add the font file to the app bundle (`ATSApplicationFontsPath` in `Info.plist`).

4. Rebuild:

   ```bash
   make run
   ```

## Where tokens are used

| Token | Used for |
|---|---|
| `background` | Window background |
| `surface` | Cards, info tiles, inputs |
| `surfaceRaised` | Secondary buttons, selected history row, placeholders |
| `border` | 1 px outlines and dividers |
| `text` / `textMuted` | Primary and secondary text |
| `accent` / `accentText` | Primary button, focus ring, "For sale", detection boxes |
| `success` / `warning` / `danger` | Status dot, valid/invalid detections, errors |
