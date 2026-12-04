import Foundation

enum EmojiAliases {
    /// Project-authored search terms, ordered by preference for each alias.
    static let table: [String: [String]] = [
        "lol": ["😂", "🤣"], "lmao": ["😂", "🤣"], "haha": ["😂", "😆", "🤣"],
        "rofl": ["🤣"], "joy": ["😂", "😊"], "happy": ["😀", "😊", "😃", "🙂", "😁"],
        "smile": ["😀", "😃", "😊", "🙂"], "grin": ["😁", "😄", "😀"],
        "sad": ["😢", "😭", "🙁", "😞"], "cry": ["😢", "😭"], "angry": ["😠", "😡"],
        "love": ["❤️", "😍", "🥰"], "heart": ["❤️", "🧡", "💛", "💚", "💙", "💜"],
        "kiss": ["😘", "😗", "💋"], "wink": ["😉"], "cool": ["😎"], "party": ["🥳", "🎉"],
        "celebrate": ["🎉", "🥳", "🎊"], "fire": ["🔥"], "hot": ["🔥"], "thumbs up": ["👍"],
        "+1": ["👍"], "thumbsup": ["👍"], "thumbs down": ["👎"], "-1": ["👎"],
        "pray": ["🙏"], "thanks": ["🙏", "😊"], "please": ["🙏"], "clap": ["👏"],
        "wave": ["👋"], "thinking": ["🤔"], "think": ["🤔"], "shrug": ["🤷"],
        "facepalm": ["🤦"], "sick": ["🤒", "🤢"], "sleep": ["😴", "💤"],
        "cat": ["🐱", "🐈"], "dog": ["🐶", "🐕"], "poop": ["💩"], "shit": ["💩"],
        "poo": ["💩"], "tada": ["🎉"], "check": ["✅", "✔️"], "checkmark": ["✅", "✔️"],
        "yes": ["✅", "👍"], "no": ["❌", "👎"], "cross": ["❌", "✖️"],
        "warning": ["⚠️"], "question": ["❓"], "exclamation": ["❗"],
        "arrow": ["→", "←", "↑", "↓"], "left": ["←", "⬅️"], "right": ["→", "➡️"],
        "up": ["↑", "⬆️"], "down": ["↓", "⬇️"], "cmd": ["⌘"], "command": ["⌘"],
        "opt": ["⌥"], "option": ["⌥"], "alt": ["⌥"], "ctrl": ["⌃"], "control": ["⌃"],
        "shift": ["⇧"], "esc": ["⎋"], "escape": ["⎋"], "enter": ["↵", "⏎"],
        "return": ["↵", "⏎"], "backspace": ["⌫"], "delete": ["⌫"], "tab": ["⇥"],
        "idk": ["🤷", "🤷‍♀️", "🤷‍♂️"], "sus": ["🤨", "🧐"], "omg": ["😱", "🤯"],
        "brb": ["🏃", "💨"], "wtf": ["🤨", "😵"], "tbh": ["💬"], "asap": ["⏱️"],
        "ok": ["👌", "✅"], "okay": ["👌", "✅"], "peace": ["✌️"], "victory": ["✌️", "🏆"],
        "muscle": ["💪"], "flex": ["💪"], "fist bump": ["🤜", "🤛"], "handshake": ["🤝"],
        "heart eyes": ["😍"], "broken heart": ["💔"], "mind blown": ["🤯"], "mindblown": ["🤯"],
        "dead": ["💀"], "skull": ["💀"], "ghost": ["👻"], "clown": ["🤡"], "eyes": ["👀"],
        "shush": ["🤫"], "zipper mouth": ["🤐"], "100": ["💯"], "fireworks": ["🎆", "🎇"],
        "cafe": ["☕"], "coffee": ["☕"], "tea": ["🍵"], "pizza": ["🍕"], "beer": ["🍺"],
        "birthday": ["🎂", "🎉"], "gift": ["🎁"], "music": ["🎵", "🎶"], "dance": ["💃", "🕺"],
        "rain": ["🌧️", "☔"], "sun": ["☀️", "🌞"], "moon": ["🌙"], "star": ["⭐", "🌟"],
        "sparkles": ["✨"], "rocket": ["🚀"], "money": ["💰", "💵"], "euro": ["€"],
        "dollar": ["$"], "pound": ["£"], "yen": ["¥"],
        ":)": ["🙂"], ":-)": ["🙂"], ";)": ["😉"], ":(": ["🙁"], ":-(": ["🙁"],
        ":d": ["😃"], "<3": ["❤️"], "</3": ["💔"], "¯\\_(ツ)_/¯": ["🤷"]
    ]
}
