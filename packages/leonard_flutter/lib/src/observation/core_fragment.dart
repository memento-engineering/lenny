import 'package:flutter/widgets.dart';

/// Best-effort Navigator 1.0 route-stack name extractor.
///
/// Walks the live element tree from [WidgetsBinding.instance.rootElement]
/// to locate the first [NavigatorState], then projects each entry whose
/// route is a [PageRoute] (which is what the Navigator 1.0 `routes:` /
/// `MaterialApp.routes` API produces) to its `settings.name`.
///
/// Returns `[]` when no rootElement, no NavigatorState, or no
/// name-bearing entries are present (Navigator 2.0 apps fall through
/// here — by design per PRD §9.2 "best-effort").
///
/// Its one caller is the settle's route hash, which asks only whether a route
/// changed. It is no part of the observation: it sees only the root
/// navigator's top route name, so it is empty under a dialog and blind to
/// nested navigators. `route_layers` ([SemanticsSnapshot.routeLayers]) says
/// where the app is.
List<String> bestEffortRouteStack() {
  final Element? root = WidgetsBinding.instance.rootElement;
  if (root == null) return const <String>[];
  NavigatorState? navigator;
  void visit(Element el) {
    if (navigator != null) return;
    if (el is StatefulElement && el.state is NavigatorState) {
      navigator = el.state as NavigatorState;
      return;
    }
    el.visitChildren(visit);
  }

  root.visitChildren(visit);
  final NavigatorState? nav = navigator;
  if (nav == null) return const <String>[];

  final List<String> out = <String>[];
  // NavigatorState exposes the active history via [Navigator.popUntil] /
  // related APIs, but those don't enumerate. The safest stable-API
  // approach is to walk via `Navigator.canPop` / `maybePop` checks; we
  // instead reach for the single name we can read without breaking
  // encapsulation: the current route's settings name. Iterating the
  // private history would couple us to framework internals.
  //
  // Strategy: use `Navigator.of(context)` semantics — read the topmost
  // route via `popUntil` callback. We avoid that: instead query each
  // overlay entry, which is the public surface that backs the route
  // stack.
  final OverlayState? overlay = nav.overlay;
  if (overlay == null) return const <String>[];
  // No public stable API to iterate the route history; project the
  // current top route name only via popUntil's predicate. We use that
  // as the single best-effort entry — the agent gets at least the
  // landing screen's name, which is the contract for "best-effort".
  String? topName;
  nav.popUntil((Route<dynamic> r) {
    topName ??= r.settings.name;
    return true;
  });
  if (topName != null && topName!.isNotEmpty) out.add(topName!);
  return out;
}
