import { writeFileSync } from "node:fs";
import type { KarabinerRules } from "./types.ts";
import {
  appById,
  closeSubLayer,
  consumer,
  createLayerSubLayers,
  defaultBrowser,
  genericDesktop,
  hold,
  LAYER_VARIABLE,
  type LayerCommand,
  mapTo,
  open,
  // biome-ignore lint/correctness/noUnusedImports: kept handy for new mappings
  shell as _shell,
  sticky,
  type SubLayers,
  window,
} from "./utils.ts";

// obsidian:// URIs (native + Advanced URI plugin) address the vault by this internal
// ID; the `obsidian` CLI addresses it by name instead.
const OBSIDIAN_VAULT = "303fb300701cd23b";
const OBSIDIAN_VAULT_NAME = "Notes";
const OBSIDIAN_CLI = "/Applications/Obsidian.app/Contents/MacOS/obsidian";

// Full path because Karabiner's shell_command runs under its own launchd agent,
// which doesn't source .zprofile (where `obsidian` gets added to PATH). The CLI's
// own `open` flag only opens the file inside the app; unlike `open obsidian://...`
// (which goes through Launch Services), it doesn't raise the app's window, so we
// chain an explicit `open -a Obsidian` to actually bring it to the foreground.
function obsidian(args: string, description: string): LayerCommand {
  return {
    to: [{ shell_command: `${OBSIDIAN_CLI} ${args} && open -a Obsidian` }],
    description,
  };
}

// Every Right Command (action layer) mapping lives in this single map. Direct
// mappings (e.g. j -> left arrow) sit next to sublayers (e.g. w -> Window). Use
// `hold("Name", ...)` for a sublayer that is active while its key is held, or
// `sticky("Name", ...)` for one that latches on until the next key press. Both list
// their keys on screen, using the name and the command descriptions.
export const actionLayer: SubLayers = {
  // Create a unique (zk-timestamped, journal-templated) note and focus Obsidian.
  spacebar: obsidian(
    `unique open vault="${OBSIDIAN_VAULT_NAME}"`,
    "Create unique note",
  ),

  // w = "Window"
  w: hold("Window", {
    semicolon: mapTo("h", ["right_command"], "Window: Hide"),
    y: window("previous-display"),
    o: window("next-display"),
    u: mapTo("tab", ["right_control", "right_shift"], "Window: Previous Tab"),
    i: mapTo("tab", ["right_control"], "Window: Next Tab"),

    k: window("top-half"),
    j: window("bottom-half"),
    h: window("left-half"),
    l: window("right-half"),

    f: window("maximize"),
    g: window("almost-maximize"),

    n: mapTo(
      "grave_accent_and_tilde",
      ["right_command"],
      "Window: Next Window",
    ),
    open_bracket: mapTo("open_bracket", ["right_command"], "Window: Back"),
    // Note: No literal connection. Both f and n are already taken.
    close_bracket: mapTo("close_bracket", ["right_command"], "Window: Forward"),

    m: window("first-third"),
    comma: window("center-third"),
    period: window("last-third"),
  }),

  // s = "System"
  e: hold("System", {
    u: mapTo("volume_increment", undefined, "System: Volume Up"),
    j: mapTo("volume_decrement", undefined, "System: Volume Down"),
    i: mapTo(
      "display_brightness_increment",
      undefined,
      "System: Brightness Up",
    ),
    k: mapTo(
      "display_brightness_decrement",
      undefined,
      "System: Brightness Down",
    ),
    l: mapTo("q", ["right_control", "right_command"], "System: Lock Screen"),
    p: mapTo("play_or_pause", undefined, "System: Play/Pause"),
    semicolon: consumer("scan_next_track", "System: Next Track"),
    // 'v'oice
    v: mapTo("spacebar", ["left_option"], "System: Voice"),
    // "T"heme
    t: open(
      "raycast://extensions/raycast/system/toggle-system-appearance",
      "System: Toggle Appearance",
    ),
    // "M"ic mute (v15.6 consumer key)
    m: consumer("microphone", "System: Mute Microphone"),
    // "D"o Not Disturb (v15.8, a generic_desktop usage rather than a key_code)
    d: genericDesktop("do_not_disturb", "System: Do Not Disturb"),
  }),

  // c = Musi*c* which isn't "m" because we want it to be on the left hand
  c: hold("Music", {
    p: consumer("play_or_pause", "Music: Play/Pause"),
    // scan_next/previous are true track-skip (fastforward/rewind only seek).
    n: consumer("scan_next_track", "Music: Next Track"),
    b: consumer("scan_previous_track", "Music: Previous Track"),
  }),

  j: mapTo("left_arrow"),
  k: mapTo("down_arrow"),
  i: mapTo("up_arrow"),
  l: mapTo("right_arrow"),
  h: mapTo("page_down"),
  y: mapTo("page_up"),
  semicolon: mapTo("delete_or_backspace"),
  // p = "Presentify" (nested sublayer). Note: this replaces the old
  // delete_forward mapping that used to live on `p`.
  p: hold("Presentify", {
    a: mapTo(
      "a",
      ["left_control", "left_shift", "left_option"],
      "Presentify: Annotate Screen",
    ),
    d: mapTo(
      "d",
      ["left_control", "left_shift", "left_option"],
      "Presentify: Annotate Without Controls",
    ),
    f: mapTo(
      "h",
      ["left_control", "left_shift", "left_option"],
      "Presentify: Highlight Cursor",
    ),
    s: mapTo(
      "s",
      ["left_control", "left_shift", "left_option"],
      "Presentify: Spotlight Cursor",
    ),
  }),
  f: mapTo("left_shift"),
  d: mapTo("left_command"),
  s: mapTo("left_option"),
  a: mapTo("left_control"),
  // Magicmove via homerow.app
  m: mapTo("m", ["right_control", "right_option", "right_shift"]),
  // Scroll mode via homerow.app
  comma: mapTo("comma", ["right_control", "right_option", "right_shift"]),

  v: mapTo("v", ["left_control", "left_option", "left_command", "left_shift"]),

  // --- Sticky sublayers ---
  // Tap Right Command + key to latch the mode on until the next key press.
  // Use `hold(...)` instead on any of these to make it hold-to-use.

  // b = "B"rowse
  b: sticky("Browse", {
    c: open(
      "https://calendar.google.com/calendar/u/0/r/week",
      "Google Calendar",
    ),
    e: open("https://gmail.com", "Gmail"),
    g: open("https://github.com", "GitHub"),
    l: open("https://leetcode.com/problemset/", "LeetCode"),
    t: open("https://monkeytype.com", "Monkeytype"),
  }),

  // g = "G"itHub
  g: sticky("GitHub", {
    h: open("https://github.com/ratoru/homepage", "homepage"),
    d: open("https://github.com/ratoru/dotfiles", "dotfiles"),
    k: open("https://github.com/ratoru/qmk_userspace", "qmk_userspace"),
  }),

  // n = "Notes"
  n: sticky("Notes", {
    // Create a unique (templated) note, then append the clipboard to it, keeping
    // the template's frontmatter intact instead of replacing it with `content=`.
    a: {
      to: [
        {
          shell_command:
            `f=$(${OBSIDIAN_CLI} unique open vault="${OBSIDIAN_VAULT_NAME}") && ` +
            `${OBSIDIAN_CLI} append path="$f" content="$(pbpaste)" vault="${OBSIDIAN_VAULT_NAME}" && ` +
            `open -a Obsidian`,
        },
      ],
      description: "Create unique note, append clipboard",
    },
    // Open today's daily note
    d: obsidian(`daily vault="${OBSIDIAN_VAULT_NAME}"`, "Open daily note"),
    // Find notes
    f: obsidian(
      `command id="switcher:open" vault="${OBSIDIAN_VAULT_NAME}"`,
      "Find notes",
    ),
    // Search notes (Omnisearch modal, not the sidebar-only core Search plugin)
    s: obsidian(
      `command id="omnisearch:show-modal" vault="${OBSIDIAN_VAULT_NAME}"`,
      "Search notes",
    ),
    // Open "C"ontact note
    c: open(
      `"obsidian://open?vault=${OBSIDIAN_VAULT}&file=Categories%2FPeople%23Contact%20today"`,
      "Contact note",
    ),
    // Paste clipboard into new note
    v: open(
      `"obsidian://new?vault=${OBSIDIAN_VAULT}&clipboard&append"`,
      "New note from clipboard",
    ),
  }),

  // o = "Open" applications
  o: sticky("Open", {
    1: appById("com.1password.1password", "1Password"),
    a: appById("md.obsidian", "Obsidian"),
    c: appById("com.apple.iCal", "Calendar"),
    d: appById("com.linear", "Linear"),
    e: appById("com.anthropic.claudefordesktop", "Claude"),
    f: defaultBrowser(),
    i: appById("com.apple.MobileSMS", "Messages"),
    m: appById("com.spotify.client", "Spotify"),
    n: appById("notion.id", "Notion"),
    s: appById("com.tinyspeck.slackmacgap", "Slack"),
    t: appById("com.superlogical.rex", "Rex"),
    v: appById("com.apple.FaceTime", "FaceTime"),
    w: appById("net.whatsapp.WhatsApp", "WhatsApp"),
    z: appById("us.zoom.xos", "Zoom"),
  }),

  // r = "Raycast"
  r: sticky("Raycast", {
    c: open(
      "raycast://extensions/thomas/color-picker/pick-color?launchType=background",
      "Color picker",
    ),
    e: open(
      "raycast://extensions/raycast/emoji-symbols/search-emoji-symbols",
      "Emoji",
    ),
    p: open(
      "raycast://extensions/raycast/raycast/confetti?launchType=background",
      "Confetti",
    ),
    h: open(
      "raycast://extensions/raycast/clipboard-history/clipboard-history",
      "Clipboard history",
    ),
    1: open(
      "raycast://extensions/VladCuciureanu/toothpick/connect-favorite-device-1",
      "Bluetooth device 1",
    ),
    2: open(
      "raycast://extensions/VladCuciureanu/toothpick/connect-favorite-device-2",
      "Bluetooth device 2",
    ),
  }),
};

const rules: KarabinerRules[] = [
  // Define the Layer key itself
  {
    description: "Action Layer Key",
    manipulators: [
      {
        description: "Right Command -> Layer Key",
        from: {
          key_code: "right_command",
          modifiers: {
            optional: ["any"],
          },
        },
        to: [
          // Pressing the layer key again starts over from any latched sublayer.
          ...closeSubLayer(),
          {
            set_variable: {
              name: LAYER_VARIABLE,
              value: 1,
            },
          },
        ],
        to_after_key_up: [
          {
            set_variable: {
              name: LAYER_VARIABLE,
              value: 0,
            },
          },
        ],
        to_if_alone: [
          {
            key_code: "escape",
          },
        ],
        type: "basic",
      },
    ],
  },

  ...createLayerSubLayers(actionLayer),

  // Must come after the layers: the first match wins, so while a sticky sublayer is
  // latched its cancel rule claims caps lock before this does.
  {
    description: "Power Caps Lock",
    manipulators: [
      {
        description: "Tap -> Escape, Hold -> Left Control",
        from: {
          key_code: "caps_lock",
          modifiers: {
            optional: ["any"],
          },
        },
        to: [
          {
            key_code: "left_control",
          },
        ],
        to_if_alone: [
          {
            key_code: "escape",
          },
        ],
        type: "basic",
      },
    ],
  },
];

const config = {
  global: {
    show_in_menu_bar: false,
    check_for_updates_on_startup: true,
  },
  profiles: [
    {
      name: "Default",
      complex_modifications: {
        rules,
      },
      virtual_hid_keyboard: {
        // I am building this for the US keyboard layout.
        keyboard_type_v2: "ansi",
      },
      devices: [
        {
          // Aurora Sweep rev1 (splitkb.com)
          identifiers: {
            is_keyboard: true,
            product_id: 60439,
            vendor_id: 36125,
          },
          ignore: true,
        },
        {
          // Kyria rev3 (splitkb.com)
          identifiers: {
            is_keyboard: true,
            product_id: 53060,
            vendor_id: 36125,
          },
          ignore: true,
        },
        {
          // Halcyon Elora rev2 (splitkb.com)
          identifiers: {
            is_keyboard: true,
            product_id: 41874,
            vendor_id: 36125,
          },
          ignore: true,
        },
      ],
    },
  ],
};

// Only write when run directly (so docs.ts can import `actionLayer` without a build
// side effect). Output path is configurable so the same script serves both the
// chezmoi source (private_karabiner.json, deployed as karabiner.json) and in-place.
if (import.meta.main) {
  const outFile = process.argv[2] ?? "karabiner.json";
  writeFileSync(outFile, JSON.stringify(config, null, 2) + "\n");
}
