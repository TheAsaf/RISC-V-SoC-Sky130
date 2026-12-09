"""Compare exact hierarchical DRC markers against the standalone locked SRAM report."""

import argparse
from collections import Counter
import json
from pathlib import Path
from xml.etree import ElementTree


def markers(report):
    database = ElementTree.parse(report)
    return Counter((item.findtext("cell"), item.findtext("category"),
                    tuple(value.text for value in item.findall("values/value")))
                   for item in database.findall("items/item"))


def compare(top_report, macro_report):
    top, macro = markers(top_report), markers(macro_report)
    common = top & macro
    return {
        "assembled_markers": sum(top.values()),
        "standalone_macro_markers": sum(macro.values()),
        "identical_hierarchical_markers": sum(common.values()),
        "assembled_only_markers": sum((top - macro).values()),
        "macro_only_markers": sum((macro - top).values()),
        "assembled_by_rule": dict(Counter({rule: sum(
            count for (_, category, _), count in top.items() if category == rule
        ) for rule in sorted({category for _, category, _ in top})})),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("assembled", type=Path)
    parser.add_argument("macro", type=Path)
    args = parser.parse_args()
    print(json.dumps(compare(args.assembled, args.macro), indent=2))


if __name__ == "__main__":
    main()
