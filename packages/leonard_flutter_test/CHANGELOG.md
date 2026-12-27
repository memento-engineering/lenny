# Changelog

## Unreleased

- **Breaking:** `assertObservationEquivalent` no longer compares `routes`,
  which `leonard_flutter` no longer reports.

## 0.2.0

Promotes `0.2.0-rc.1` to stable.

- **Breaking: requires `leonard_flutter ^0.4.0`** (the `captureScreenshot`
  signature wave). Migration: move the `leonard_flutter` constraint to `^0.4.0`
  and drop the `captureScreenshot` argument. No API changes in this package.

## 0.2.0-rc.1

- Require `leonard_flutter ^0.4.0-rc.1` (the `captureScreenshot` signature wave).
  No API changes in this package.

## 0.1.1

- Declare the direct `flutter` SDK dependency so Flutter-aware tooling runs
  this test-support package with the Flutter test runner.

## 0.1.0

- Initial release: test-only VM-service and observation-equivalence helpers
  extracted from `leonard_flutter`.
