# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

Open `Pip.xcodeproj` in Xcode and run with ⌘R. There is no CLI build system — all building happens through Xcode. Target is macOS (not iOS).

## Architecture

Pip is a native macOS SwiftUI app that uses `~/todo.txt` as its backing store, following the [todo.txt format](https://github.com/todotxt/todo.txt).

**Data flow:** `TodoStore` (the single source of truth) reads/writes `~/todo.txt` on every mutation. It is injected into the view hierarchy via `.environment(store)` and observed with `@Observable`.

**Key files:**
- `TaskItem.swift` — value type representing one task; handles todo.txt serialization (`toTodoLine()`) and parsing (`from(line:)`). Supports priority (`(A)`), creation date, and completion date per the todo.txt spec.
- `TodoStore.swift` — `@Observable` class holding the task array; all mutations call `save()` immediately after.
- `ContentView.swift` — list view with inline editing. `editingID` tracks which row is in edit mode; committing an empty title deletes the task.
- `PipApp.swift` — app entry point; sets default window size.

**todo.txt format used:**
- Incomplete: `(A) 2026-01-15 task title`
- Complete: `x 2026-01-20 2026-01-15 task title`
