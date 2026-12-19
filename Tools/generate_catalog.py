"""Rebuild Resources/catalog.json with Python 3.9+ and an internet connection.

Run `python3 Tools/generate_catalog.py` only when updating the bundled catalog.
Keep Resources/Unicode-LICENSE.txt with the data and review it on upgrades.
"""

import hashlib
import json
from pathlib import Path
from urllib.request import urlopen
import xml.etree.ElementTree as ET


OUTPUT = Path(__file__).resolve().parents[1] / "Resources" / "catalog.json"
EMOJI = "https://www.unicode.org/Public/18.0.0/emoji/emoji-test.txt"
CLDR = "https://raw.githubusercontent.com/unicode-org/cldr/release-49/common"
SHA256 = {
    EMOJI: "8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a",
    f"{CLDR}/annotations/en.xml": "14d0e9bb5003c085250df4ac7bd7ba1e26d92e74174d7a3a2f42dc16e07fb155",
    f"{CLDR}/annotations/fr.xml": "0260cb3610c3c3a0aea24093f679f18e8e8f4bb42c8093aac7608ebbde70a6d5",
    f"{CLDR}/annotationsDerived/en.xml": "a4a6c1a4c341d94179cb116623c5f44c47400a5bc55da483423ef7430ecf622e",
    f"{CLDR}/annotationsDerived/fr.xml": "68162c5d006c308b1ed99c6dfc8cdebe611e55ccd0addddfe375dce2510d0fcc",
}
CATEGORIES = (
    "Smileys & Emotion", "People & Body", "Animals & Nature", "Food & Drink",
    "Travel & Places", "Activities", "Objects", "Symbols", "Flags",
)


def fetch(url):
    with urlopen(url, timeout=30) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != SHA256[url]:
        raise ValueError(f"Unexpected content from {url}. Review the source before updating.")
    return data


def load_annotations(language):
    names, keywords = {}, {}
    for directory in ("annotations", "annotationsDerived"):
        root = ET.fromstring(fetch(f"{CLDR}/{directory}/{language}.xml"))
        for item in root.iter("annotation"):
            key = item.attrib["cp"]
            if item.get("type") == "tts":
                names[key] = item.text
            else:
                keywords[key] = [word.strip() for word in item.text.split("|")]
    return names, keywords


def is_variant(emoji, subgroup):
    if any("🏻" <= char <= "🏿" for char in emoji):
        return True
    # Keep one couple, kiss and pair of people holding hands. The classic
    # family pictograph (👪) is listed separately under person-symbol.
    if subgroup == "family":
        return emoji not in {"🧑‍🤝‍🧑", "💏", "💑"}
    if subgroup == "person-symbol" and emoji.startswith("🧑\u200d"):
        return True
    if emoji in {"🫃", "🫄", "🤶", "🧑‍🎄"}:
        return True
    # Retain the neutral form for roles, gestures and activities. Keep the
    # original sequence intact for everything else, including flags and hearts.
    if emoji.startswith(("👨\u200d", "👩\u200d")):
        return True
    return any("\u200d" + suffix in emoji for suffix in "♂♀➡🦰🦱🦲🦳")


def catalog():
    en_names, en_words = load_annotations("en")
    fr_names, fr_words = load_annotations("fr")
    for line in fetch(EMOJI).decode("utf-8").splitlines():
        if line.startswith("# group: "):
            group = line.removeprefix("# group: ")
        elif line.startswith("# subgroup: "):
            subgroup = line.removeprefix("# subgroup: ")
        elif "; fully-qualified" in line:
            points = line.split(";", 1)[0].split()
            emoji = "".join(chr(int(point, 16)) for point in points)
            if group == "People & Body" and is_variant(emoji, subgroup):
                continue
            # CLDR omits the emoji presentation selector from annotation keys.
            key = emoji.replace("\ufe0f", "")
            words = [fr_names[key], *en_words[key], *fr_words[key]]
            yield {
                "emoji": emoji,
                "name": en_names[key],
                "keywords": list(dict.fromkeys(words)),
                "category": CATEGORIES.index(group),
            }


if __name__ == "__main__":
    entries = list(catalog())
    if len({entry["emoji"] for entry in entries}) != len(entries):
        raise ValueError("Duplicate emoji")
    if list(dict.fromkeys(entry["category"] for entry in entries)) != list(range(len(CATEGORIES))):
        raise ValueError("Missing or unexpected categories")
    lines = [json.dumps(entry, ensure_ascii=False, separators=(",", ":")) for entry in entries]
    OUTPUT.write_text("[\n" + ",\n".join(lines) + "\n]\n", encoding="utf-8")
    print(f"Wrote {len(entries)} emoji to {OUTPUT}")
