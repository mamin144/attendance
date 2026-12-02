import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/feed/model/post_model.dart';
import 'package:attendance/features/feed/service/feed_service.dart';

part 'feed_state.dart';

/// Cubit for managing feed state
///
/// Responsibilities:
/// - Stream posts from Firestore
/// - Create new posts
/// - Toggle likes
/// - Handle errors
class FeedCubit extends Cubit<FeedState> {
  final FeedService feedService;
  StreamSubscription<List<PostModel>>? _subscription;

  FeedCubit({required this.feedService}) : super(const FeedState()) {
    _startWatchingPosts();
  }

  /// Start watching posts from Firestore
  void _startWatchingPosts() {
    _subscription?.cancel();
    _subscription = feedService.watchPosts().listen(
      (posts) => emit(state.copyWith(isLoading: false, posts: posts)),
      onError: (e) => emit(
        state.copyWith(isLoading: false, errorMessage: friendlyErrorMessage(e)),
      ),
    );
  }

  /// Create a new post
  Future<void> createPost({
    required UserModel user,
    required String text,
  }) async {
    try {
      await feedService.createPost(user: user, text: text);
      clearError();
    } catch (e) {
      emit(state.copyWith(errorMessage: friendlyErrorMessage(e)));
    }
  }

  /// Toggle like on a post
  Future<void> toggleLike(PostModel post) async {
    try {
      await feedService.toggleLike(post);
      clearError();
    } catch (e) {
      emit(state.copyWith(errorMessage: friendlyErrorMessage(e)));
    }
  }

  /// Clear error message
  void clearError() => emit(state.copyWith(errorMessage: null));

  /// Refresh posts manually
  void refresh() => _startWatchingPosts();

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
