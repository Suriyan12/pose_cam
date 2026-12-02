import 'package:flutter/widgets.dart';

/// App-wide route observer. Screens holding hardware resources (the camera) subscribe with
/// [RouteAware] to release them while another *page* covers them.
///
/// Typed to [PageRoute] on purpose: popup routes (menus, dialogs, bottom sheets) shown on top of
/// the camera screen must not release the camera.
final RouteObserver<PageRoute<dynamic>> routeObserver = RouteObserver<PageRoute<dynamic>>();
