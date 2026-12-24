import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

const webPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
  },
);

enum RouteTransitionKind { backFallback }

Page<void> platformRoutePage(GoRouterState state, Widget child) {
  if (state.extra == RouteTransitionKind.backFallback) {
    return NoTransitionPage<void>(key: state.pageKey, child: child);
  }

  return MaterialPage<void>(key: state.pageKey, child: child);
}

extension PageNavigation on BuildContext {
  /// Opens [location], unless the first tap of a double tap has opened it.
  void pushOnce(String location) {
    final router = GoRouter.of(this);
    if (router.state.uri != Uri.parse(location)) {
      router.push(location);
    }
  }

  /// Whether the page or dialog of this context is on top. After it was closed
  /// this is false, so that a second tap does not close the page below too.
  bool get isOnTop => ModalRoute.of(this)?.isCurrent ?? true;

  void closeDialog<T>([T? result]) {
    if (isOnTop) {
      Navigator.of(this).pop(result);
    }
  }

  void popOrGoBack(String location) {
    if (!isOnTop) {
      return;
    }
    if (canPop()) {
      pop();
      return;
    }
    go(location, extra: RouteTransitionKind.backFallback);
  }
}
