---
name: web-dotnet
description: Implement or fix UI in a .NET web app (Razor Pages, MVC, Blazor, Web Forms, .aspx, and app JavaScript). Use when the change lives in the .NET web project itself. Do not use for Angular/React SPAs, API-only work, or SQL schema changes.
---

## Engineering Flow execution gate

Follow docs/engineering-flow/workflow.md in the target repository. Understand demand, present a technical plan, receive human approval, implement, execute only approved tests, gather criterion-linked evidence, deliver. Existing explicit authorization persists. Investigation/plan do not authorize implementation. Absence of a test request does not automatically authorize tests: highlight missing validation and ask whether to include it. If only implementation is approved, deliver it as unvalidated with pending checks. Material changes in scope, behavior, architecture/contracts, dependencies, security/data or validation return to the human. This gate governs execution steps below; no automatic delegation or second provider is required.

# .NET web UI

Use only when the `web` profile is installed. Follow the repository's existing UI stack; do not introduce Blazor, a SPA, or a new JS framework.

1. Confirm the UI stack from project files: ASP.NET Core 3.1+ (Razor Pages, MVC, Blazor) or .NET Framework (Web Forms, MVC 5, `web.config`).
2. Read the closest existing screen or endpoint and copy its layout, binding names, validation, and error/empty/loading states. When the task creates a new screen, or a screen with no clear equivalent, in a repository that already has a UI, search for the existing visual pattern in this order: (1) the project's documented visual pattern, if any; (2) the layout, master page, theme, shared CSS, and components already in use; (3) the most similar existing screen. If a pattern is found, record in the plan which screen or file was the reference and copy the structure, spacing, components, and states of that reference. If none is found, do not design by guesswork: ask the human for a reference screen and wait for that indication before implementing. Only if the human says there is no reference, use a neutral minimum and state that explicitly in the plan for approval. Do not adopt Apple, Material, Fluent, or Carbon as the system's visual. The pattern found in the system itself always prevails over any external guide. A visual adjustment must not change routes, binding, rules, or content.
3. Keep server-side validation. Client validation may assist; it must not replace server checks.
4. Preserve model-binding field names, routes, partials, components, antiforgery tokens, and shared scripts.
5. Respect the functional vs. visual boundary: structure, fields, routes, menus, and rules belong to the functional implementation; visual styling, component CSS, and accessibility adjustments must not alter routes, binding, or displayed business behavior.
6. Do not duplicate domain rules in the UI. Do not change public API contracts unless the request includes them.
7. Read `references/web-dotnet-checklist.md` before touching Web Forms ViewState, `web.config`, or a mixed Framework/Core solution.
8. Validate with confirmed repository commands only. Provide a short manual scenario when UI automation is unavailable.

Return stack detected, files changed, preserved contracts, validation, and residual risk.
