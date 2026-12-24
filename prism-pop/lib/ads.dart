// AdMob ads. Google TEST ad units are used until the owner's AdMob
// payment profile is complete and real units are created; swapping to
// real income is only changing the three unit ids below (and the app id
// in AndroidManifest.xml). Test ads never earn money and are safe to tap.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'backend.dart';

class Ads {
  Ads._();
  static final Ads instance = Ads._();

  // Google official test units (Android).
  static const String bannerUnit = 'ca-app-pub-3940256099942544/6300978111';
  static const String interstitialUnit =
      'ca-app-pub-3940256099942544/1033173712';
  static const String rewardedUnit = 'ca-app-pub-3940256099942544/5224354917';

  InterstitialAd? _interstitial;
  RewardedAd? _rewarded;
  bool _started = false;

  Future<void> init() async {
    if (_started) return;
    _started = true;
    try {
      await MobileAds.instance.initialize();
      _loadInterstitial();
      _loadRewarded();
    } catch (_) {
      // Ads must never stop the game from running.
    }
  }

  void _loadInterstitial() {
    InterstitialAd.load(
      adUnitId: interstitialUnit,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) => _interstitial = ad,
        onAdFailedToLoad: (_) => _interstitial = null,
      ),
    );
  }

  void _loadRewarded() {
    RewardedAd.load(
      adUnitId: rewardedUnit,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => _rewarded = ad,
        onAdFailedToLoad: (_) => _rewarded = null,
      ),
    );
  }

  // Full-screen ad every 10 levels (reaching level 10, 20, 30...).
  // Calls [done] after, so play continues in the same game.
  void showInterstitial(VoidCallback done) {
    final ad = _interstitial;
    if (ad == null) {
      _loadInterstitial();
      done();
      return;
    }
    _interstitial = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadInterstitial();
        done();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _loadInterstitial();
        done();
      },
    );
    Backend.instance.log('ad_interstitial');
    ad.show();
  }

  // Rewarded ad for Second Chance / extra power-up. [onReward] runs only
  // when the user actually earns the reward; [onUnavailable] otherwise.
  void showRewarded({
    required VoidCallback onReward,
    required VoidCallback onUnavailable,
  }) {
    final ad = _rewarded;
    if (ad == null) {
      _loadRewarded();
      onUnavailable();
      return;
    }
    _rewarded = null;
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadRewarded();
        // Apply the reward only once the ad is closed and the player is
        // back in the game, so power-ups/Second Chance take effect
        // visibly instead of behind the ad.
        if (earned) {
          onReward();
        } else {
          onUnavailable();
        }
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _loadRewarded();
        onUnavailable();
      },
    );
    Backend.instance.log('ad_rewarded');
    ad.show(onUserEarnedReward: (_, __) => earned = true);
  }
}

// Bottom banner shown on home and game screens (test unit).
class BannerAdBox extends StatefulWidget {
  const BannerAdBox({super.key});

  @override
  State<BannerAdBox> createState() => _BannerAdBoxState();
}

class _BannerAdBoxState extends State<BannerAdBox> {
  BannerAd? _ad;
  bool _loaded = false;
  Timer? _retry;
  int _failures = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _ad?.dispose();
    _ad = BannerAd(
      adUnitId: Ads.bannerUnit,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          _failures = 0;
          if (mounted) setState(() => _loaded = true);
          Backend.instance.log('ad_banner');
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (identical(_ad, ad)) _ad = null;
          // Offline / no fill: retry quietly with backoff (30s, 60s,
          // then every 2 min). The game and dragging never wait on it;
          // the reserved 50px space stays put, so nothing jumps.
          _failures++;
          final wait = _failures == 1
              ? const Duration(seconds: 30)
              : _failures == 2
                  ? const Duration(seconds: 60)
                  : const Duration(minutes: 2);
          _retry?.cancel();
          _retry = Timer(wait, () {
            if (mounted && !_loaded) _load();
          });
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Fixed reserved height whether the ad has loaded or not, and a
    // RepaintBoundary so the ad platform-view never repaints (or
    // blocks) the game while a piece is being dragged.
    return RepaintBoundary(
      child: SizedBox(
        height: 50,
        child: _loaded && _ad != null
            ? Center(
                child: SizedBox(
                  width: _ad!.size.width.toDouble(),
                  height: _ad!.size.height.toDouble(),
                  child: AdWidget(ad: _ad!),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}
