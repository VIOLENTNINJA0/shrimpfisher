\# ShrimpFisher (Godot)

\- Godot 4.8 only, GDScript, Mobile renderer. Never use Godot 3 syntax.

\- Target: iPad and iPhone (iOS) first, Android later. Developed on Windows.

\- Folders: scenes/, scripts/, shaders/. Keep game logic separate from

&#x20; visuals and UI.

\- Small steps: change only what the prompt asks for.

\- Do not add native plugins without asking.

\- The old Swift project is reference only; do not edit it.

\- To check for errors, run the Godot console exe whose path is in tools/ipad.ps1 with:
  --headless --path . --quit-after 120
  Read the output and fix any script errors before finishing. This does not check how things look.
