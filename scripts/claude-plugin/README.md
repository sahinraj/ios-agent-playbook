# iOS Playbook

A planning, slicing and verification playbook for AI coding agents doing iOS, iPadOS and macOS work in Swift, SwiftUI and SwiftData. It is one skill with five modes that makes the agent size the risk, read the project before planning, work in small verified slices and report with evidence.

Version {{VERSION}}. Source, changelog and other install options: https://github.com/sahinraj/ios-agent-playbook

## Use it

Start with the map. It is a one-time cost per repo and every later task is better for it:

```text
/ios-playbook map
```

Then give it work:

- `/ios-playbook fix the crash when an inspection is deleted while sync is running`
- `/ios-playbook plan make inspection numbers unique (the app has shipped)`
- `/ios-playbook execute .playbook/plans/unique-inspection-number.md`
- `/ios-playbook verify`

You will see the level and the plan before any edit, and a report with evidence at the end.

## Pair it with a domain skill

The playbook is process only and does not teach Swift. For Swift 6, SwiftUI and SwiftData knowledge, add iOS Swift Master next to it: https://github.com/sahinraj/ios-swift-master-copilot

## License

MIT. See LICENSE.

This is an independent community project and is not affiliated with or endorsed by Apple, GitHub, Microsoft, or Anthropic.
