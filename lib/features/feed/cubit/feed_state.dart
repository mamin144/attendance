part of 'feed_cubit.dart';

/// State for feed with isLoading, posts list, and error message
class FeedState extends Equatable {
  final bool isLoading;
  final List<PostModel> posts;
  final String? errorMessage;

  const FeedState({
    this.isLoading = true,
    this.posts = const [],
    this.errorMessage,
  });

  /// Copy with for creating modified copies
  FeedState copyWith({
    bool? isLoading,
    List<PostModel>? posts,
    String? errorMessage,
  }) {
    return FeedState(
      isLoading: isLoading ?? this.isLoading,
      posts: posts ?? this.posts,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [isLoading, posts, errorMessage];
}
