{ ... }:
{
  # Rebuild and switch Home Manager after editing shared rules or adapters.
  _module.args.agentInstructions = harness:
    builtins.readFile ../../agents/AGENTS.md + "\n"
    + builtins.readFile (../../agents/adapters + "/${harness}/AGENTS.md");
}
