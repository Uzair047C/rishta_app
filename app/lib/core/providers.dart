import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'auth_providers.dart';
import 'models.dart';

/// ------------------------------------------------------------------ api

/// API provider with auth storage for token management
final apiProvider = Provider<Api>((ref) {
  final authStorage = ref.watch(authStorageProvider);
  return Api(
    authStorage: authStorage,
    // Refresh died with a definite auth failure (storage already cleared) —
    // flip the UI back to login instead of leaving it half-authenticated.
    // onSessionExpired is attached by authProvider after construction to
    // avoid an apiProvider <-> authProvider initialization cycle.
  );
});

/// --------------------------------------------------------- repositories

/// Generic read-only remote collection. Every list endpoint is one of these,
/// so the fetch-and-parse code exists once rather than per resource.
class RemoteRepo<T> {
  const RemoteRepo(this._api, this._path, this._fromJson, {this.key = 'items'});

  final Api _api;
  final String _path;
  final T Function(Map<String, dynamic>) _fromJson;
  final String key;

  Future<List<T>> list({Map<String, Object?>? query}) =>
      _api.listOf(_path, _fromJson, query: query, key: key);
}

final matchesRepoProvider = Provider<RemoteRepo<MatchSummary>>(
  (ref) => RemoteRepo(ref.watch(apiProvider), '/matches', MatchSummary.fromJson, key: 'matches'),
);

/// ------------------------------------------------------- async notifier

/// Shared lifecycle for every remotely-backed notifier: subclasses supply
/// [fetch] and inherit build, refresh and error mapping.
abstract class RemoteAsync<T> extends AsyncNotifier<T> {
  Api get api => ref.read(apiProvider);

  Future<T> fetch(Api api);

  @override
  Future<T> build() => fetch(api);

  /// Re-fetches, keeping previous data visible while refetching.
  /// Uses AsyncValue.guard so the UI doesn't flicker.
  Future<void> reload() async {
    state = await AsyncValue.guard(() => fetch(api));
  }
}


/// ------------------------------------------------------------ profile

final myProfileProvider = AsyncNotifierProvider<MyProfileNotifier, MyProfile>(
  MyProfileNotifier.new,
);

class MyProfileNotifier extends RemoteAsync<MyProfile> {
  // Onboarding screens emit UI-friendly values ('Sunni', 'strictly_practising',
  // 'Married', Set<Tag>) — the backend DTO is camelCase + lowercase enums with
  // forbidNonWhitelisted, so every save is normalized here at the single
  // choke point instead of in every screen.
  static const _sect = {'Sunni': 'sunni', 'Shia': 'shia', 'Other': 'other', 'Prefer not to say': 'prefer_not_to_say'};
  static const _practice = {
    'strictly_practising': 'strictly',
    'actively_practising': 'actively',
    'occasionally_practising': 'occasionally',
    'not_practising': 'not_practising',
    'strictly': 'strictly',
    'actively': 'actively',
    'occasionally': 'occasionally',
  };
  static const _marital = {
    'Never married': 'never_married',
    'Divorced': 'divorced',
    'Separated': 'separated',
    'Annulled': 'annulled',
    'Widowed': 'widowed',
    'Married': 'married',
  };

  /// Public for tests: maps onboarding UI values to backend DTO shape.
  static Map<String, Object?> normalizeProfileSave(Map<String, Object?> body) {
    final out = <String, Object?>{};
    for (final e in body.entries) {
      switch (e.key) {
        case 'sect':
          out[e.key] = _sect[e.value] ?? e.value;
        case 'religious_practice_level':
          out['religiousPracticeLevel'] = _practice[e.value] ?? e.value;
        case 'marital_status':
          out['maritalStatus'] = _marital[e.value] ?? e.value;
        case 'interests':
          out['interestIds'] = [
            for (final v in e.value as Iterable)
              v is Tag ? v.id : int.tryParse('$v') ?? v,
          ];
        case 'personality_traits':
          out['personalityTraits'] = [
            for (final v in e.value as Iterable)
              v is TagItem ? v.label : '$v',
          ];
        default:
          out[e.key] = e.value;
      }
    }
    return out;
  }

  @override
  Future<MyProfile> fetch(Api api) =>
      api.get('/profile', (j) => MyProfile.fromJson(j as Map<String, dynamic>));

  Future<void> save(Map<String, Object?> body) async {
    await api.post('/profile', body: normalizeProfileSave(body));
    await reload();
  }

  Future<void> addPhoto(String url, {bool makePrimary = false}) async {
    await api.post('/profile/photo', body: {'objectPath': url, 'makePrimary': makePrimary});
    await reload();
  }
}

/// Tag catalogue for the interest/language pickers.
final tagsProvider = FutureProvider<({List<Tag> interests, List<Tag> languages})>((ref) async {
  final api = ref.watch(apiProvider);
  return api.get('/profile/interests', (j) {
    final map = j as Map<String, dynamic>;
    return (
      interests: Json.children(map, 'interests', Tag.fromJson),
      languages: Json.children(map, 'languages', Tag.fromJson),
    );
  });
});

/// Interest categories for the onboarding flow.
final interestCategoriesProvider = FutureProvider<List<TagCategory>>((ref) async {
  final api = ref.watch(apiProvider);
  return api.get('/profile/interest-categories', (j) {
    final map = j as Map<String, dynamic>;
    final categoriesJson = Json.children(map, 'categories', (j) => j);
    return categoriesJson.map((categoryJson) {
      final name = Json.str(categoryJson, 'name');
      final tagsJson = Json.children(categoryJson, 'tags', Tag.fromJson);
      final tags = tagsJson.map<TagItem>((tag) => TagItem(
            id: tag.id,
            label: tag.label,
            iconCode: null,
          )).toList();
      return TagCategory(name: name, tags: tags);
    }).toList();
  });
});

/// Personality categories for the onboarding flow.
final personalityCategoriesProvider = FutureProvider<List<TagCategory>>((ref) async {
  final api = ref.watch(apiProvider);
  return api.get('/profile/personality-categories', (j) {
    final map = j as Map<String, dynamic>;
    final categoriesJson = Json.children(map, 'categories', (j) => j);
    return categoriesJson.map((categoryJson) {
      final name = Json.str(categoryJson, 'name');
      final tagsJson = Json.children(categoryJson, 'tags', Tag.fromJson);
      final tags = tagsJson.map<TagItem>((tag) => TagItem(
            id: tag.id,
            label: tag.label,
            iconCode: null,
          )).toList();
      return TagCategory(name: name, tags: tags);
    }).toList();
  });
});


/// ----------------------------------------------------------- filters

class FeedFilters {
  const FeedFilters({
    this.minAge = 18,
    this.maxAge = 60,
    this.radiusKm,
    this.religiousPracticeLevel,
    this.sect,
    this.maritalStatus,
    this.education,
  });

  final int minAge;
  final int maxAge;
  final int? radiusKm;

  /// Faith / lifestyle filters (gap doc #1). Values are the backend enum
  /// literals, e.g. 'sunni', 'strictly', 'never_married'.
  final String? religiousPracticeLevel;
  final String? sect;
  final String? maritalStatus;
  final String? education;

  /// Faith filters that are actually set — the sheet shows a "filters on" pill.
  int get activeCount => [
        religiousPracticeLevel,
        sect,
        maritalStatus,
        education,
      ].where((f) => f != null).length;

  FeedFilters copyWith({
    int? minAge,
    int? maxAge,
    int? radiusKm,
    bool clearRadius = false,
    String? religiousPracticeLevel,
    String? sect,
    String? maritalStatus,
    String? education,
    bool clearFaith = false,
  }) =>
      FeedFilters(
        minAge: minAge ?? this.minAge,
        maxAge: maxAge ?? this.maxAge,
        radiusKm: clearRadius ? null : (radiusKm ?? this.radiusKm),
        religiousPracticeLevel:
            clearFaith ? null : (religiousPracticeLevel ?? this.religiousPracticeLevel),
        sect: clearFaith ? null : (sect ?? this.sect),
        maritalStatus: clearFaith ? null : (maritalStatus ?? this.maritalStatus),
        education: clearFaith ? null : (education ?? this.education),
      );

  Map<String, Object?> toQuery() => {
        'minAge': minAge,
        'maxAge': maxAge,
        if (radiusKm != null) 'radiusKm': radiusKm,
        if (religiousPracticeLevel != null) 'religiousPracticeLevel': religiousPracticeLevel,
        if (sect != null) 'sect': sect,
        if (maritalStatus != null) 'maritalStatus': maritalStatus,
        if (education != null) 'education': education,
      };
}

final feedFiltersProvider = StateProvider<FeedFilters>((_) => const FeedFilters());

/// -------------------------------------------------------------- feed

/// Page state for keyset pagination. The cursor is the opaque `nextCursor`
/// string the backend returns — the client never rebuilds it from card fields.
class FeedPage {
  const FeedPage({required this.cards, this.nextCursor});

  final List<FeedCard> cards;
  final String? nextCursor;
}

final feedProvider = AsyncNotifierProvider<FeedNotifier, FeedPage>(FeedNotifier.new);

class FeedNotifier extends RemoteAsync<FeedPage> {
  FeedPage _page = const FeedPage(cards: []);

  @override
  Future<FeedPage> fetch(Api api) async {
    final query = {
      ...ref.read(feedFiltersProvider).toQuery(),
      if (_page.nextCursor != null) 'cursor': _page.nextCursor,
    };
    final next = await api.get<FeedPage>('/feed', (j) {
      final map = j as Map<String, dynamic>;
      return FeedPage(
        cards: Json.children(map, 'candidates', FeedCard.fromJson),
        nextCursor: Json.optStr(map, 'nextCursor'),
      );
    }, query: query);
    // Dedupe on append: a repeated scroll trigger or a retry must not render
    // the same profile twice.
    final seen = _page.cards.map((c) => c.userId).toSet();
    _page = FeedPage(
      cards: [
        ..._page.cards,
        ...next.cards.where((c) => !seen.contains(c.userId)),
      ],
      nextCursor: next.nextCursor,
    );
    return _page;
  }

  /// Load next page of feed; no-op when a page returned no cursor (end of list).
  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final keep = _page;
    try {
      await reload();
    } on ApiException {
      _page = keep; // pagination cursor stays consistent for the retry
      rethrow;
    }
  }

  /// Reset to first page (used by filters).
  Future<void> reset() async {
    _page = const FeedPage(cards: []);
    await reload();
  }

  /// Optimistically drops the swiped card, then reconciles the quota from the
  /// server response — the server's count is authoritative, never an estimate.
  Future<LikeResult?> like(FeedCard card) async {
    final previous = _page;
    _drop(card.userId);
    ref.invalidate(subscriptionProvider);
    try {
      return await api.post('/feed/like', body: {'userId': card.userId}, parse: (j) {
        return LikeResult.fromJson(j as Map<String, dynamic>);
      });
    } on ApiException {
      _page = previous; // put the card back; the like did not land
      state = AsyncValue.data(previous);
      rethrow;
    }
  }

  Future<void> pass(FeedCard card) async {
    final previous = _page;
    try {
      await api.post('/feed/pass', body: {'userId': card.userId});
      _drop(card.userId);
    } on ApiException {
      _page = previous;
      state = AsyncValue.data(previous);
      rethrow;
    }
  }

  Future<void> block(FeedCard card, {String? reason}) async {
    final previous = _page;
    try {
      await api.post('/feed/block', body: {
        'userId': card.userId,
        if (reason != null) 'reason': reason,
      });
      _drop(card.userId);
      ref.invalidate(matchesProvider);
    } on ApiException {
      _page = previous;
      state = AsyncValue.data(previous);
      rethrow;
    }
  }

  void _drop(String userId) {
    _page = FeedPage(
      cards: _page.cards.where((c) => c.userId != userId).toList(growable: false),
      nextCursor: _page.nextCursor,
    );
    state = AsyncValue.data(_page);
  }
}

/// ----------------------------------------------------------- matches

final matchesProvider =
    AsyncNotifierProvider<MatchesNotifier, List<MatchSummary>>(MatchesNotifier.new);

class MatchesNotifier extends RemoteAsync<List<MatchSummary>> {
  @override
  Future<List<MatchSummary>> fetch(Api api) => ref.read(matchesRepoProvider).list();

  /// Spec 1.2 — unmatch is separate from block/report.
  Future<void> unmatch(String matchId) async {
    await api.delete('/matches/$matchId');
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncValue.data(
      current.where((m) => m.matchId != matchId).toList(growable: false),
    );
  }
}

/// ----------------------------------------------------- notification

final notificationPrefsProvider =
    AsyncNotifierProvider<NotificationPrefsNotifier, NotificationPrefs>(
  NotificationPrefsNotifier.new,
);

class NotificationPrefsNotifier extends RemoteAsync<NotificationPrefs> {
  @override
  Future<NotificationPrefs> fetch(Api api) =>
      api.get('/notifications/preferences', (j) => NotificationPrefs.fromJson(j as Map<String, dynamic>));

  Future<void> set(NotificationPrefs prefs) async {
    state = AsyncValue.data(prefs); // toggles feel instant; server confirms next read
    final confirmed = await api.put('/notifications/preferences', body: {
      'newLike': prefs.newLike,
      'newMatch': prefs.newMatch,
      'newMessage': prefs.newMessage,
      'marketing': prefs.marketing,
    }, parse: (j) => NotificationPrefs.fromJson(j as Map<String, dynamic>));
    state = AsyncValue.data(confirmed);
  }
}

/// ------------------------------------------------------ subscription

final subscriptionProvider = FutureProvider<Subscription>((ref) async {
  final api = ref.watch(apiProvider);
  return api.get('/subscription', (j) => Subscription.fromJson(j as Map<String, dynamic>));
});