# Finds the last note, if it is today's note it doesn't do anything
# otherwise it takes all unchecked tasks in the note and put them
# in a new daily note with its template

import datetime
import pathlib
import sys

DEFAULT_DIR = pathlib.Path.home() / "Documents/vault/daily"


def get_notes_dir() -> pathlib.Path:
    path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_DIR
    try:
        return path.resolve(strict=True)
    except FileNotFoundError:
        sys.exit(f"Could not find path '{path}'")


def get_last_note(note_dir: pathlib.Path, today: str) -> pathlib.Path | None:
    """Most recent note before today, or None"""
    notes = sorted(p for p in note_dir.glob("*.md") if p.stem < today)
    return notes[-1] if notes else None


def get_unchecked_tasks(note: pathlib.Path) -> list[str]:
    return [
        line
        for line in note.read_text().splitlines()
        if line.lstrip().startswith("- [ ] ")
    ]


def create_daily_note(path: pathlib.Path, today: str, tasks: list[str]) -> None:
    body: str = "\n".join(tasks)
    path.write_text(f"# {today}\n## Tasks\n{body}\n## Notes\n## Journal\n")


def main() -> None:
    notes_dir = get_notes_dir()
    today = datetime.date.today().isoformat()
    new_note = notes_dir / f"{today}.md"

    if new_note.exists():
        print("Today's note already exists, nothing to do")
        return

    last_note = get_last_note(notes_dir, today)
    tasks = get_unchecked_tasks(last_note) if last_note else []

    create_daily_note(new_note, today, tasks)
    print(f"Last note found: {last_note.name if last_note else 'none'}")
    print(f"Created note {new_note.name} with {len(tasks)} tasks")


if __name__ == "__main__":
    main()
