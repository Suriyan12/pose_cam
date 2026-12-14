import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:posecam/features/monetization/ad_service.dart';

/// Ads without the SDK: banners are placeholder boxes, rewarded ads succeed or fail on demand.
class FakeAdService implements AdService {
  FakeAdService({this.rewardResult = true, bool ready = true}) : _ready = ValueNotifier(ready);

  bool rewardResult;
  final ValueNotifier<bool> _ready;
  int rewardedShown = 0;
  final leftCamera = <bool>[];

  @override
  Future<void> initialize() async => _ready.value = true;

  @override
  ValueListenable<bool> get ready => _ready;

  @override
  bool privacyOptionsRequired = false;

  int privacyOptionsShown = 0;

  @override
  Future<void> showPrivacyOptions() async => privacyOptionsShown++;

  @override
  Widget banner(BannerPlacement placement) =>
      SizedBox(key: ValueKey('fakeBanner_${placement.name}'), height: 50, width: double.infinity);

  @override
  Future<bool> showRewarded() async {
    rewardedShown++;
    return rewardResult;
  }

  @override
  Future<void> onLeftCamera({required bool tookPhoto}) async => leftCamera.add(tookPhoto);
}
