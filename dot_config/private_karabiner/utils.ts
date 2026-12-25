import type {
  Conditions,
  ConsumerKeyCode,
  GenericDesktopKeyCode,
  KarabinerRules,
  KeyCode,
  Manipulator,
  ModifiersKeys,
  To,
} from "./types.ts";

/**
 * Custom way to describe a command in a layer
 */
export interface LayerCommand {
  to: To[];
  description?: string;
  /**
   * Extra conditions AND-ed onto this command's generated manipulator conditions.
   * Use `withConditions(...)` to attach them for context-aware bindings.
   */
  conditions?: Conditions[];
}

export type LayerKeySublayer = {
  // The ? is necessary, otherwise we'd have to define something for _every_ key code
  [key_code in KeyCode]?: LayerCommand;
};

/** A nested layer. Create one with `hold(...)` or `sticky(...)`. */
export interface SubLayer {
  /** Title of the on-screen hint. */
  name: string;
  /** Latch until the next key press, instead of being active only while held. */
  sticky: boolean;
  commands: LayerKeySublayer;
}

/** The value of a top-level layer key: a direct command or a sublayer. */
export type SubLayers = {
  [key_code in KeyCode]?: LayerCommand | SubLayer;
};

/** 1 while the layer key is held, 0 otherwise. */
export const LAYER_VARIABLE = "action_layer";

/**
 * Holds the key of the active sublayer (e.g. "o"), or 0 when there is none. Because
 * it is a single variable, two sublayers can never be active at the same time.
 */
const SUBLAYER_VARIABLE = "action_sublayer";
const NO_SUBLAYER = 0;

const HINT_ID = "action_sublayer_hint";
/** How long a hold-to-use sublayer key is held before its hint appears. */
const HINT_DELAY_MILLISECONDS = 400;

/** How the hint shows keys whose name isn't simply the character they type. */
const KEY_LABELS: { [key_code in KeyCode]?: string } = {
  semicolon: ";",
  comma: ",",
  period: ".",
  open_bracket: "[",
  close_bracket: "]",
};

const MODIFIER_KEYS = [
  "left_control",
  "left_shift",
  "left_option",
  "left_command",
  "right_control",
  "right_shift",
  "right_option",
] as const satisfies KeyCode[];

function setSubLayer(value: KeyCode | typeof NO_SUBLAYER): To {
  return { set_variable: { name: SUBLAYER_VARIABLE, value } };
}

function subLayerIs(value: KeyCode | typeof NO_SUBLAYER): Conditions {
  return { type: "variable_if", name: SUBLAYER_VARIABLE, value };
}

function subLayerIsNot(value: KeyCode | typeof NO_SUBLAYER): Conditions {
  return { type: "variable_unless", name: SUBLAYER_VARIABLE, value };
}

const layerIsHeld: Conditions = {
  type: "variable_if",
  name: LAYER_VARIABLE,
  value: 1,
};

/** Leave whichever sublayer is active and remove its on-screen hint. */
export function closeSubLayer(): To[] {
  return [
    setSubLayer(NO_SUBLAYER),
    { set_notification_message: { id: HINT_ID, text: "" } },
  ];
}

/** The on-screen hint of a sublayer: its name plus one line per command. */
function showHint({ name, commands }: SubLayer): To {
  const lines = Object.entries(commands).map(([key, { description = "" }]) => {
    const label = KEY_LABELS[key as KeyCode] ?? key.toUpperCase();
    // The title already says "Window", so "Window: Hide" only needs "Hide".
    return `${label}  ${description.replace(`${name}: `, "")}`;
  });
  return {
    set_notification_message: {
      id: HINT_ID,
      text: [name, ...lines].join("\n"),
    },
  };
}

/**
 * Build the manipulators for a single sublayer, e.g. Layer + O ("Open") so that
 * Layer + O + S opens Slack. A hold sublayer is active only while its key is held, and
 * shows its hint if you pause on it; pressing a command key first cancels the hint. A
 * sticky one latches on, shows its hint at once, and closes after running a command.
 */
function createSubLayer(
  sublayer_key: KeyCode,
  subLayer: SubLayer,
): Manipulator[] {
  const { sticky, commands } = subLayer;

  const toggle: Manipulator = {
    description: `Toggle ${sticky ? "sticky " : ""}sublayer ${sublayer_key}`,
    type: "basic",
    from: { key_code: sublayer_key, modifiers: { optional: ["any"] } },
    ...(sticky
      ? { to: [setSubLayer(sublayer_key), showHint(subLayer)] }
      : {
          to: [setSubLayer(sublayer_key)],
          to_if_held_down: [showHint(subLayer)],
          to_after_key_up: closeSubLayer(),
          parameters: {
            "basic.to_if_held_down_threshold_milliseconds":
              HINT_DELAY_MILLISECONDS,
          },
        }),
    conditions: [layerIsHeld, subLayerIs(NO_SUBLAYER)],
  };

  const commandManipulators = Object.entries(commands).map(
    ([command_key, command]): Manipulator => ({
      ...command,
      type: "basic",
      from: {
        key_code: command_key as KeyCode,
        modifiers: { optional: ["any"] },
      },
      to: [...command.to, ...(sticky ? closeSubLayer() : [])],
      conditions: [subLayerIs(sublayer_key), ...(command.conditions ?? [])],
    }),
  );

  return [toggle, ...commandManipulators];
}

/**
 * Close a latched sticky sublayer on any key it doesn't map. The key itself is
 * swallowed, except for modifiers: those still go through, so that e.g. Command + C
 * keeps working while a sublayer is latched. Must come after all sublayer commands.
 */
function createStickyCancelRule(holdSubLayerKeys: KeyCode[]): KarabinerRules {
  const conditions = [
    subLayerIsNot(NO_SUBLAYER),
    ...holdSubLayerKeys.map(subLayerIsNot),
  ];
  return {
    description: "Action Layer: unmapped key cancels sticky sublayer",
    manipulators: [
      ...MODIFIER_KEYS.map(
        (key_code): Manipulator => ({
          type: "basic",
          from: { key_code, modifiers: { optional: ["any"] } },
          to: [...closeSubLayer(), { key_code }],
          conditions,
        }),
      ),
      {
        type: "basic",
        from: { any: "key_code", modifiers: { optional: ["any"] } },
        to: closeSubLayer(),
        conditions,
      },
    ],
  };
}

/**
 * A sublayer that is active only while its key is held. `name` titles the on-screen
 * hint, which appears after a short pause.
 */
export function hold(name: string, commands: LayerKeySublayer): SubLayer {
  return { name, sticky: false, commands };
}

/**
 * A sublayer that latches on when tapped and stays active until the next key press (a
 * mapped key runs its command, an unmapped key just cancels). `name` titles the
 * on-screen hint. Swap with `hold(...)` to change the behavior; nothing else to edit.
 */
export function sticky(name: string, commands: LayerKeySublayer): SubLayer {
  return { name, sticky: true, commands };
}

export function isLayerCommand(
  value: LayerCommand | SubLayer,
): value is LayerCommand {
  return "to" in value;
}

/**
 * Create the rules for every key of the layer: direct commands, hold-to-use
 * sublayers and sticky sublayers.
 */
export function createLayerSubLayers(subLayers: SubLayers): KarabinerRules[] {
  const holdSubLayerKeys: KeyCode[] = [];

  const rules = Object.entries(subLayers).map(([k, value]): KarabinerRules => {
    const key = k as KeyCode;
    if (isLayerCommand(value)) {
      return {
        description: `Action Layer + ${key}`,
        manipulators: [
          {
            ...value,
            type: "basic",
            from: { key_code: key, modifiers: { optional: ["any"] } },
            conditions: [
              layerIsHeld,
              subLayerIs(NO_SUBLAYER),
              ...(value.conditions ?? []),
            ],
          },
        ],
      };
    }

    if (!value.sticky) holdSubLayerKeys.push(key);
    return {
      description: `Action Layer ${value.sticky ? "sticky " : ""}sublayer "${key}"`,
      manipulators: createSubLayer(key, value),
    };
  });

  return [...rules, createStickyCancelRule(holdSubLayerKeys)];
}

/**
 * Utility for creating basic remappings like "i -> ctrl + tab"
 */
export function mapTo(
  key_code: KeyCode,
  modifiers?: ModifiersKeys[],
  description?: string,
): LayerCommand {
  return {
    to: [{ key_code, ...(modifiers !== undefined && { modifiers }) }],
    ...(description !== undefined && { description }),
  };
}

/**
 * Send a consumer (media / system) usage key, e.g. scan_next_track or microphone.
 * Prefer this over the legacy `key_code` media aliases.
 */
export function consumer(
  consumer_key_code: ConsumerKeyCode,
  description?: string,
): LayerCommand {
  return {
    to: [{ consumer_key_code }],
    ...(description !== undefined && { description }),
  };
}

/**
 * Send a generic desktop usage, e.g. do_not_disturb.
 */
export function genericDesktop(
  generic_desktop: GenericDesktopKeyCode,
  description?: string,
): LayerCommand {
  return {
    to: [{ generic_desktop }],
    ...(description !== undefined && { description }),
  };
}

/**
 * Shortcut for "open" shell command. `description` is what the keymap and the
 * on-screen hint show.
 */
export function open(
  what: string,
  description: string = `Open ${what}`,
): LayerCommand {
  return { to: [{ shell_command: `open ${what}` }], description };
}

/**
 * Open/activate the default web browser, whichever one macOS is set to. Looked up on
 * every press, so changing the default in System Settings needs no rebuild.
 */
export function defaultBrowser(): LayerCommand {
  const lookup =
    'ObjC.import("AppKit"); ' +
    "$.NSWorkspace.sharedWorkspace.URLForApplicationToOpenURL(" +
    '$.NSURL.URLWithString("https://example.com")).path.js';
  return open(
    `-a "$(osascript -l JavaScript -e '${lookup}')"`,
    "Default browser",
  );
}

/**
 * Utility function to create a LayerCommand from a tagged template literal
 * where each line is a shell command to be executed.
 */
export function shell(
  strings: TemplateStringsArray,
  ...values: unknown[]
): LayerCommand {
  const commands = strings.reduce((acc, str, i) => {
    const value = i < values.length ? values[i] : "";
    const lines = (str + value)
      .split("\n")
      .filter((line) => line.trim() !== "");
    acc.push(...lines);
    return acc;
  }, [] as string[]);

  return {
    to: commands.map((command) => ({
      shell_command: command.trim(),
    })),
    description: commands.join(" && "),
  };
}

/** "top-half" -> "Top Half" */
function titleCase(name: string): string {
  return name
    .split("-")
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1))
    .join(" ");
}

/**
 * Shortcut for managing window sizing
 */
export function window(name: string): LayerCommand {
  return {
    to: [
      {
        // shell_command: `open -g rectangle://execute-action?name=${name}`,
        shell_command: `open -g raycast://extensions/raycast/window-management/${name}`,
      },
    ],
    description: `Window: ${titleCase(name)}`,
  };
}

/**
 * Open/activate an app by name via `open -a`, which resolves the app through Launch
 * Services (so it works regardless of whether it lives in /Applications or
 * /System/Applications). For a shell-free native launch, use `appById` instead.
 */
export function app(name: string): LayerCommand {
  return open(`-a '${name}.app'`, name);
}

/**
 * Open/activate an app natively (no shell) by bundle identifier, path-independent,
 * e.g. "com.apple.Safari". Prefer this over `app` when you have the bundle id.
 */
export function appById(
  bundle_identifier: string,
  name?: string,
): LayerCommand {
  return {
    to: [{ software_function: { open_application: { bundle_identifier } } }],
    description: name ?? bundle_identifier,
  };
}

/**
 * Switch to a recent app via the frontmost-application history (1 = previous app).
 */
export function previousApp(index = 1): LayerCommand {
  return {
    to: [
      {
        software_function: {
          open_application: { frontmost_application_history_index: index },
        },
      },
    ],
    description: `Switch to previous app (${index})`,
  };
}

/**
 * Attach extra conditions to a command so it only fires in a given context.
 * e.g. withConditions(mapTo("s", ["left_command"]), focusedRoleIs("AXTextArea")).
 */
export function withConditions(
  cmd: LayerCommand,
  ...conditions: Conditions[]
): LayerCommand {
  return { ...cmd, conditions: [...(cmd.conditions ?? []), ...conditions] };
}

/**
 * Condition: the accessibility role of the focused UI element equals `role`
 * (e.g. "AXTextArea", "AXTextField"). Requires Accessibility permission (v16.0).
 */
export function focusedRoleIs(role: string): Conditions {
  return {
    type: "variable_if",
    name: "accessibility.focused_ui_element.role_string",
    value: role,
  };
}

/**
 * Condition: one of the given app bundle identifiers is frontmost.
 */
export function frontmostAppIs(...bundle_identifiers: string[]): Conditions {
  return { type: "frontmost_application_if", bundle_identifiers };
}
