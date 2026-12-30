# Polish

A macOS menu-bar tool that rewrites text with Apple Intelligence, on your Mac. It is meant for quick replies to clients in any app or website. It shows up to three versions, and you choose one.

It also translates copied text on your Mac. Translation does not need Apple Intelligence.

It works through copy and paste, so it needs no Accessibility permission. Your text stays on the Mac. The app has no account, no API key, and no server.

## Use it

1. Select the text you wrote and press **⌘C** to copy it. Keep the text selected if you want the polished version to replace it.
2. Press **⌃⌥P** (Control + Option + P). You can also choose **Polish Clipboard** from the menu-bar icon.
3. A small panel appears next to the pointer with up to three versions:
   - **1 · Clear** fixes spelling, grammar, and punctuation and keeps your wording.
   - **2 · Professional** is polite and suitable for a client.
   - **3 · Concise** is shorter and keeps the important points.
4. Press **1**, **2**, or **3**, or click a version. Polish copies that version to the clipboard and confirms: “Copied. Press ⌘V to paste it.”
5. Press **⌘V** to paste the polished version. If the original text is still selected, the paste replaces it.

## Tones

Click the Polish icon in the menu bar and choose **Tones…**.

Each tone has two parts:

- **Name**: the label shown above that version in the panel, such as “Professional”.
- **Description**: the instruction sent to Apple Intelligence that says how to write that version.

The three default tones use these descriptions:

| Name | Description |
|---|---|
| Clear | The draft proofread: fix every spelling, grammar, capitalization, and punctuation error, including capital letters at the start of each sentence. Keep the writer's wording, tone, and greeting. |
| Professional | A polite, professional version suitable for sending to a client. Courteous and confident, with complete sentences. Do not make it stiff or overly formal. |
| Concise | A shorter version that keeps every important point and the original meaning. It must still be grammatical, polite, and natural to read. |

In the Tones window:

- Click **+** to add a tone, then edit its name and description.
- Select a tone and click **−** to delete it.
- Use the checkbox beside a tone to show or hide it in the panel.
- Use the up and down arrows to change the order of the tones.
- Click **Restore Defaults** to return to Clear, Professional, and Concise.

Changes are saved automatically. Polish generates the tones in groups of three, so more tones take longer. Number keys **1** to **9** copy the matching option. For options after 9, use the arrow keys and **Return**, or click the option.

## Translate text

1. Select the text and press **⌘C** to copy it.
2. Press **⌃⌥T** (Control + Option + T). You can also choose **Translate Clipboard** from the menu-bar icon.
3. A panel appears next to the pointer. The original text is already filled in, and you can edit it. The translation appears below it.
4. Choose the target language from the menu. The first time, Polish uses your Mac’s preferred language, or English if the copied text is already in that language. After that, it remembers the last target language you chose.
5. Press **Return**, or click **Copy translation**. If you are editing the original text, press **⌘Return** to copy. Polish confirms: “Copied. Press ⌘V to paste it.”
6. Press **⌘V** to paste the translation.

Use the swap button to reverse the languages. Press **⌘R** to translate again. The panel stays on top when you switch to another window. Press **Esc** or click the close button to close it.

If a language is supported but not downloaded yet, macOS asks for permission to download it. The panel stays open while that prompt is up.

You can also select text, right-click it, and choose **Services › Translate Text**.

## Change the shortcut

The default shortcut is **⌃⌥P**. To change it, click the Polish icon in the menu bar and choose **Change Shortcut…**. Click the current shortcut, then press the new key combination. Include **⌃**, **⌥**, or **⌘**, or use a function key such as **F6**. Press **Esc** to cancel recording. **Restore Default** returns to **⌃⌥P**.

The default translate shortcut is **⌃⌥T**. Change it with **Change Translate Shortcut…**. The polish and translate shortcuts cannot be the same.

Polish remembers the shortcuts after you quit. If macOS or another app already uses the combination, Polish keeps your previous shortcut and asks you to choose another one.

You can also select text, right-click it, and choose **Services › Polish Text**. This sends the selected text to Polish without copying it first.

| Key | Action |
|---|---|
| `1` `2` `3` | Copy that version to the clipboard |
| `↑` `↓` then `Return` | Move the highlight and copy the highlighted version |
| `C` | Copy the highlighted version |
| `R` | Generate the versions again |
| `O` | Show or hide the original text |
| `Esc` or click outside | Close without copying anything |

Press **⌘Z** in the original app to undo a paste.

The tool keeps names, numbers, dates, prices, and links as you wrote them, and it writes in the language of your draft. Check a version before sending it, because a rewrite can still change a nuance.

## Requirements

- macOS 26 or later
- Apple Intelligence turned on in **System Settings › Apple Intelligence & Siri** to polish text
- Translation works on the Mac without Apple Intelligence. The first time you use a language, macOS may ask to download it.

## Build and run

```sh
./build.sh
open build/Polish.app
```

To keep it available, copy `build/Polish.app` to `/Applications`, open it, and turn on **Launch at Login** from the menu-bar icon.
