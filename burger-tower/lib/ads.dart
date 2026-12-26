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
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<bool>? _rewardedLoading;
  Future<bool>? _interstitialLoading;
  Timer? _rewardedRetry;
  Timer? _interstitialRetry;
  int _rewardedFailures = 0;
  int _interstitialFailures = 0;

  Future<void> init() {
    if (_initialized) {
      _loadInterstitial();
      _loadRewarded();
      return Future.value();
    }
    // Join an in-flight init; a failed init clears the future so a
    // later tap (e.g. Hint) can retry instead of being stuck forever
    // because the first attempt happened offline.
    return _initFuture ??= () async {
      try {
        await MobileAds.instance.initialize();
        _initialized = true;
        _loadInterstitial();
        _loadRewarded();
      } catch (_) {
        // Ads must never stop the game from running.
        _initFuture = null;
      }
    }();
  }

  Duration _retryWait(int failures) => failures <= 1
      ? const Duration(seconds: 5)
      : failures == 2
          ? const Duration(seconds: 15)
          : failures == 3
              ? const Duration(seconds: 30)
              : const Duration(minutes: 1);

  // Load (or join the in-flight load of) the next interstitial.
  // A failed load retries by itself with backoff: previously one
  // offline failure at startup meant no full-screen ad ever loaded
  // again until the player tapped a power-up, and that tap then
  // failed instantly with nothing visibly happening.
  Future<bool> _loadInterstitial() {
    if (_interstitial != null) return Future.value(true);
    final inFlight = _interstitialLoading;
    if (inFlight != null) return inFlight;
    _interstitialRetry?.cancel();
    final completer = Completer<bool>();
    _interstitialLoading = completer.future;
    InterstitialAd.load(
      adUnitId: interstitialUnit,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitial = ad;
          _interstitialFailures = 0;
          _interstitialLoading = null;
          if (!completer.isCompleted) completer.complete(true);
        },
        onAdFailedToLoad: (_) {
          _interstitial = null;
          _interstitialLoading = null;
          _interstitialFailures++;
          _interstitialRetry?.cancel();
          _interstitialRetry =
              Timer(_retryWait(_interstitialFailures), _loadInterstitial);
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    );
    return completer.future;
  }

  // Same self-retrying load for the rewarded ad (Perfect Scoop / Remove Scoop / Hint /
  // +30s / Second Chance all depend on this one).
  Future<bool> _loadRewarded() {
    if (_rewarded != null) return Future.value(true);
    final inFlight = _rewardedLoading;
    if (inFlight != null) return inFlight;
    _rewardedRetry?.cancel();
    final completer = Completer<bool>();
    _rewardedLoading = completer.future;
    RewardedAd.load(
      adUnitId: rewardedUnit,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewarded = ad;
          _rewardedFailures = 0;
          _rewardedLoading = null;
          if (!completer.isCompleted) completer.complete(true);
        },
        onAdFailedToLoad: (_) {
          _rewarded = null;
          _rewardedLoading = null;
          _rewardedFailures++;
          _rewardedRetry?.cancel();
          _rewardedRetry = Timer(_retryWait(_rewardedFailures), _loadRewarded);
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    );
    return completer.future;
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
    var settled = false;
    void finish() {
      if (settled) return;
      settled = true;
      _loadInterstitial();
      done();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) =>
          Backend.instance.log('ad_interstitial'),
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        finish();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        finish();
      },
    );
    try {
      ad.show();
    } catch (_) {
      finish();
    }
  }

  // Rewarded ad for Perfect Scoop / Remove Scoop / Hint / +20s / Second Chance.
  // [onReward] runs only when the user actually earns the reward;
  // [onUnavailable] otherwise (skipped, failed, or no ad could load).
  //
  // If no ad is ready yet this WAITS for one to load (retrying for up
  // to ~15 seconds) and then shows it, instead of failing the tap
  // instantly. That instant failure was the "power-up chap dile kore na"
  // bug: offline at startup, the first load failed, nothing ever
  // retried, and tapping a power-up did nothing the player could see.
  // The caller shows a loading overlay while this waits.
  Future<void> showRewarded({
    required VoidCallback onReward,
    required VoidCallback onUnavailable,
  }) async {
    if (!_initialized) {
      // Never let a hung init leave the loading overlay up forever.
      await init().timeout(const Duration(seconds: 5), onTimeout: () {});
    }
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (_rewarded == null && DateTime.now().isBefore(deadline)) {
      final remaining = deadline.difference(DateTime.now());
      final loaded =
          await _loadRewarded().timeout(remaining, onTimeout: () => false);
      if (loaded && _rewarded != null) break;
      if (!DateTime.now().isBefore(deadline)) break;
      // A load attempt failed (offline / no fill): brief pause, then
      // try again right away rather than waiting out the backoff
      // timer while the player is staring at the loading overlay.
      _rewardedRetry?.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    final ad = _rewarded;
    if (ad == null) {
      _loadRewarded(); // keep trying in the background for next time
      onUnavailable();
      return;
    }
    _rewarded = null;
    var earned = false;
    var settled = false;
    var showed = false;
    Timer? showWatchdog;
    void finish() {
      if (settled) return;
      settled = true;
      showWatchdog?.cancel();
      _loadRewarded(); // preload the next one
      // Apply the reward only once the ad is closed and the player is
      // back in the game, so power-ups/Second Chance take effect visibly
      // instead of behind the ad.
      if (earned) {
        onReward();
      } else {
        onUnavailable();
      }
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        showed = true;
        showWatchdog?.cancel();
        Backend.instance.log('ad_rewarded');
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        finish();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        finish();
      },
    );
    // If show() silently never presents (no showed/dismissed/failed
    // callback), settle as unavailable instead of leaving the
    // loading overlay and _adBusy stuck forever.
    showWatchdog = Timer(const Duration(seconds: 10), () {
      if (!showed) finish();
    });
    try {
      ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      finish();
    }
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
