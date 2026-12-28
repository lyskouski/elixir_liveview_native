## Stage 6: documentation

Document the finished work for a developer who will use or extend it.

- Write the page at the path given below: what was built, how to use it with a short working example, how it works inside, keyboard use, hotkeys and screen reader behavior where they apply, the limits, and links to the ADR.
- Describe what the diff really does, not what the ticket hoped for.
- Add one line linking the page to the index in `docs/implementation-flow/README.md`. Replace the text "TBD" if it is still there.
- The page is also included in a LaTeX document, so use plain Markdown: headings, lists, links and fenced code. No HTML and no tables.
- If the root `README.md` is now wrong, correct it, but do not touch the roadmap section. The pipeline removes the finished item itself.
