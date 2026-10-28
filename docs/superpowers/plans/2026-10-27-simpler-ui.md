# Simpler UI implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans inline; one independent whole-change review at the end.

**Goal:** Apply the approved concise student/teacher layout without losing existing actions or submission safeguards.
**Architecture:** Home owns authentication and foreground queue lifecycle. A SavedWorkScreen embeds existing downloads/outbox lists under tabs; optional embedded mode avoids nested app bars. Secondary card actions use labeled popup menus and details dialogs. Existing repository APIs remain unchanged.
**Tech Stack:** Flutter3.38.5/Dart3.10.4, existing Material theme and dependencies.
**Spec:** docs/superpowers/specs/2026-10-27-simpler-ui-design.md

## Global Constraints
- Preserve reading content, existing backend, offline queue safety and account isolation.
- Student: Reading, Saved work, Progress. Teacher: Classes, Materials, Students.
- Account-only workspace action; confirmed logout inside Account; Back never signs out.
- One primary action per saved card; meaningful visible state/error and accessible overflow actions.
- No billing/deployment, no automatic GitHub builds, no unrelated feature additions.

## Review Focus
- Saved work must open when cloud home loading fails.
- Nested tab lists must scroll at320px and enlarged text without losing actions.
- Graded download still exposes passage and read-only questions through its menu.
- Class-scoped approval must not act on a different class's requests.
- Menu navigation must preserve resume position, drafts and stable queued answers.

### Task1: Navigation and grouped student workspace
Files: lib/screens.dart; new lib/saved_work_screen.dart; lib/downloads_screen.dart; test/simpler_ui_test.dart; adapt navigation expectations in existing tests.
Interfaces: SavedWorkScreen(repository,user) embeds DownloadsScreen(embedded:true), OutboxScreen(embedded:true); Home keeps coordinator active on all tabs and avoids cloud-body blocking for Saved work.
- [x] Write widget tests for offline Saved access, merged reading destination, account-only header and safe Back; observe RED.
- [x] Implement nav/body mapping and grouped activity actions; preserve pull refresh and filters.
- [x] Run targeted/full suite and commit.

### Task2: Cards and teacher/account cleanup
Files: lib/downloads_screen.dart, lib/outbox_screen.dart, lib/screens.dart, lib/account_screen.dart; new lib/ui_details.dart; tests.
Interfaces: showUiDetails(context,title,content) is read-only help; saved-card menus reuse existing callbacks. Teacher class sheet receives selected class and filters its request IDs before approval.
- [x] Write tests for download overflow/removal preserving drafts, submission details/locked review, class code/request actions, teacher three-tab navigation and narrow/enlarged layouts; observe RED.
- [x] Implement primary/secondary grouping and shorten routine copy, retaining save/error/state notices and account actions.
- [x] Run targeted/full tests, formatting and analysis; inspect actual rendered Flutter phone views; commit.

### Task3: Review and delivery
- [x] Fresh independent review against spec, regression-test/fix important issues and run full suite.
- [x] Record validation and phone acceptance limits; push a feature branch and draft PR based on current main (PR12 was merged during implementation). Do not dispatch Actions or merge.
