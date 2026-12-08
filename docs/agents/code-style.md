## Code Style Guidelines

### Swift (iOS)

- Follow Apple's Swift API Design Guidelines
- Use SwiftUI for all new UI code
- Prefer value types (structs) over reference types (classes)
- Use `@MainActor` for UI-related code
- Follow existing patterns in the codebase
- Use meaningful variable and function names
- Add comments only when the code isn't self-explanatory
- Keep each screen/view/controller focused on a single responsibility. If a screen contains distinct sections, repeated patterns, or section-specific state/logic, split it into subviews/components and move non-UI logic into a ViewModel. Use line counts only as guardrails: aim for ≤500 lines per view/controller and ≤40 lines per function; refactor into named components when exceeding those limits. Always reuse existing components instead of re-implementing near-identical UI.
- Typography: stick to SF Pro / system fonts (or Inter where specified) for a confident, neutral tone.
- Color palette: blacks, whites, and neutral grays with subtle accent colors reserved for UX cues (progress indicators, toggles, CTA states).
- Backgrounds: true or near-black Liquid Glass surfaces; ensure text respects AA contrast in light and dark modes.
- Copywriting: concise, Apple-style language—capitalize sparingly and avoid filler text.
- Accessibility: test against Dynamic Type, avoid low-contrast combinations, and never rely on color alone for meaning.

### TypeScript/React (Web)

- Use TypeScript strict mode
- Prefer functional components with hooks
- Use Tailwind CSS for styling
- Follow Next.js App Router conventions
- Handle loading and error states properly
- Use React Server Components where appropriate

