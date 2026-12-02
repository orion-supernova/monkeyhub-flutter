import 'chat_user.dart';

/// One side of a merge offer: who the account is and what is in it.
///
/// Counts stop at [MergeOffer.countCap] + 1, so a card says "200+" rather
/// than the server reading a whole friend list to fill a label.
class MergeAccountCard {
  const MergeAccountCard({
    required this.userId,
    required this.username,
    required this.name,
    required this.avatarStorageId,
    required this.createdAt,
    required this.chats,
    required this.friends,
  });

  final String userId;
  final String username;
  final String name;
  final String? avatarStorageId;
  final DateTime createdAt;
  final int chats;
  final int friends;

  /// A [ChatUser] just complete enough for [UserAvatar].
  ChatUser get asUser => ChatUser(
        id: userId,
        username: username,
        name: name,
        avatarStorageId: avatarStorageId,
      );

  factory MergeAccountCard.fromJson(Map<String, dynamic> j) => MergeAccountCard(
        userId: j['userId'].toString(),
        username: j['username'].toString(),
        name: (j['name'] ?? j['username']).toString(),
        avatarStorageId: j['avatarStorageId'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (j['createdAt'] as num).toInt(),
        ),
        chats: (j['chats'] as num? ?? 0).toInt(),
        friends: (j['friends'] as num? ?? 0).toInt(),
      );
}

/// The server's answer when the Apple/Google sign-in being linked already
/// belongs to another MonkeyHub account: the two accounts, and a short-lived
/// offer to make them one (`backend/convex/accountMergeLink.ts`).
class MergeOffer {
  const MergeOffer({
    required this.offerId,
    required this.provider,
    required this.expiresAt,
    required this.current,
    required this.other,
  });

  /// Counts above this are shown as "200+" (the server's `COUNT_CAP`).
  static const countCap = 200;

  final String offerId;

  /// The provider wire name ("apple" / "google") that was being linked.
  final String provider;
  final DateTime expiresAt;

  /// The account this device is signed in to.
  final MergeAccountCard current;

  /// The account the linked sign-in belongs to.
  final MergeAccountCard other;

  bool get expired => DateTime.now().isAfter(expiresAt);

  static MergeOffer? maybeFromJson(Object? res) {
    if (res is! Map || res['status'] != 'mergeOffer') return null;
    final j = res.cast<String, dynamic>();
    return MergeOffer(
      offerId: j['offerId'].toString(),
      provider: j['provider'].toString(),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        (j['expiresAt'] as num).toInt(),
      ),
      current: MergeAccountCard.fromJson(
        (j['current'] as Map).cast<String, dynamic>(),
      ),
      other: MergeAccountCard.fromJson(
        (j['other'] as Map).cast<String, dynamic>(),
      ),
    );
  }
}
