## Stage 1: roadmap

Read the goal and study the existing code. Add a roadmap for the whole initiative to `README.md`, above "Getting started". Leave the rest of the file unchanged.

Use exactly this shape, because a script parses it:

    <!-- factory:roadmap:start -->
    ## Roadmap

    ### Phase 1: <name>

    <One or two sentences: what works for a user when this phase is done.>

    - [ ] **R-001** <Title>: <outcome that can be checked>
    <!-- factory:roadmap:end -->

- Each item is one line, and ids increase without gaps.
- Each item must be small enough to implement, test and review as one pull request, and must leave the main branch working.
- Items are executed strictly from top to bottom, so order them by dependency.
- Start with the decisions everything depends on: what is kept from the current LiveView Native code, how rendering works on each platform, and how a screen and its widgets are described.
- Reach one thin example app running on one platform early. Widen to more components and platforms after that.
- Cover screen management comparable to Kivy, a component library comparable to Flutter, and Windows, Linux, macOS, iOS, Android and Web.
- Prefer items that can be verified by `mix test` on Linux. Items that need another system are verified by a CI job on that system, an emulator or a simulator. Do not plan items that need a person. Where an account or a secret is required, the item builds and tests everything without it, and describes the one-time setup in a guide.
