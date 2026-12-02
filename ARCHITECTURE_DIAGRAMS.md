# MVVM + Cubit Architecture Visual Guide

## Application Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                          USER INTERFACE (View)                  │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  LoginView │ FeedTab │ TasksTab │ ProfileTab │ AppShell  │   │
│  └──────────────────────────────────────────────────────────┘   │
│         │                                              │          │
│         └──────────────────┬─────────────────────────┘          │
└─────────────────────────────┼──────────────────────────────────┘
                              │
                    ┌─────────┴─────────┐
                    │                   │
              BlocListener           BlocBuilder
            (side effects)        (UI state rebuild)
                    │                   │
┌───────────────────┴───────────────────┴──────────────────────────┐
│              STATE MANAGEMENT (Cubit) Layer                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐           │
│  │ LoginCubit   │  │  FeedCubit   │  │ TasksCubit   │ ...       │
│  │  + state     │  │   + state    │  │  + state     │           │
│  └──────────────┘  └──────────────┘  └──────────────┘           │
│         │                  │                 │                   │
│         └──────────────────┼─────────────────┘                   │
│                            │                                      │
└────────────────────────────┼──────────────────────────────────────┘
                             │
                             ├── emit(state)
                             │   (state changes)
                             │
┌────────────────────────────┼──────────────────────────────────────┐
│           STATE (Data Classes) Layer                             │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐           │
│  │ LoginState   │  │  FeedState   │  │ TasksState   │ ...       │
│  │ + Equatable  │  │ + Equatable  │  │ + Equatable  │           │
│  └──────────────┘  └──────────────┘  └──────────────┘           │
│                                                                   │
│  Properties: isLoading, data, errorMessage                       │
└────────────────────────────┼──────────────────────────────────────┘
                             │
                             │ (delegates work)
                             │
┌────────────────────────────┼──────────────────────────────────────┐
│          BUSINESS LOGIC (Service) Layer                          │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐           │
│  │ AuthService  │  │ FeedService  │  │ TasksService │ ...       │
│  │              │  │              │  │              │           │
│  │ • signIn()   │  │ • watchPosts │  │ • createTask │           │
│  │ • signUp()   │  │ • createPost │  │ • updateStat │           │
│  │ • getUser()  │  │ • toggleLike │  │ • watchUsers │           │
│  └──────────────┘  └──────────────┘  └──────────────┘           │
│                                                                   │
│  Error Handling: throw AppException()                            │
└────────────────────────────┼──────────────────────────────────────┘
                             │
                             │ (transform & serialize)
                             │
┌────────────────────────────┼──────────────────────────────────────┐
│               DATA MODELS (Model) Layer                          │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐           │
│  │  UserModel   │  │  PostModel   │  │ TaskModel    │ ...       │
│  │ + toMap()    │  │ + toMap()    │  │ + toMap()    │           │
│  │ + fromDoc()  │  │ + fromDoc()  │  │ + fromDoc()  │           │
│  │ + Equatable  │  │ + Equatable  │  │ + Equatable  │           │
│  └──────────────┘  └──────────────┘  └──────────────┘           │
│                                                                   │
│  Properties: id, name, status, etc.                              │
└────────────────────────────┼──────────────────────────────────────┘
                             │
                             │ (CRUD operations)
                             │
┌─────────────────────────────┴──────────────────────────────────────┐
│                    FIREBASE / EXTERNAL APIs                       │
│  ┌────────────────────────────────────────────────────────────┐   │
│  │  Firebase Auth  │  Cloud Firestore  │  Realtime Database  │   │
│  └────────────────────────────────────────────────────────────┘   │
│                                                                   │
│  Collections: users, posts, tasks, attendance                    │
└───────────────────────────────────────────────────────────────────┘
```

## Data Flow Example: Creating a Post

```
FeedTab (UI)
    │
    ├─ User clicks "Create Post"
    │
    └─→ context.read<FeedCubit>().createPost(user, text)
         │
         └─→ FeedCubit.createPost()
              │
              ├─ Calls feedService.createPost()
              │
              └─→ FeedService.createPost()
                   │
                   ├─ Validates text (not empty)
                   │
                   └─→ Firebase Firestore
                        │
                        └─→ Creates document in 'posts' collection
                             │
                             └─ Returns (success or error)
                                  │
                                  └─→ FeedService returns to FeedCubit
                                       │
                                       └─→ FeedCubit clears error or emits error state
                                            │
                                            └─→ View rebuilds via BlocBuilder
                                                 │
                                                 └─→ User sees result (success/error)

Real-time Update Flow:
Firestore triggers snapshot update
    │
    └─→ FeedService stream emits new posts list
         │
         └─→ FeedCubit receives and emits FeedState(posts: updatedList)
              │
              └─→ BlocBuilder rebuilds
                   │
                   └─→ UI shows new post immediately
```

## Feature Module Structure

```
features/auth/
├── model/
│   └── user_model.dart
│       ├─ UserModel class
│       ├─ Properties: uid, name, email, role, etc.
│       ├─ Methods: isAdmin(), canAssignTasks()
│       └─ Serialization: fromFirestore(), toFirestore()
│
├── service/
│   └── auth_service.dart
│       ├─ AuthService class
│       ├─ Methods: signIn(), signUp(), getUser(), signOut()
│       ├─ Error handling: Custom AppException
│       └─ Dependency injection: FirebaseAuth, FirebaseFirestore
│
├── cubit/
│   ├─ login_cubit.dart
│   │  └─ LoginCubit class
│   │     ├─ State: LoginState
│   │     └─ Method: login()
│   │
│   ├─ login_state.dart
│   │  └─ LoginState (sealed class)
│   │     ├─ LoginInitial
│   │     ├─ LoginLoading
│   │     ├─ LoginSuccess(user)
│   │     └─ LoginError(message)
│   │
│   ├─ signup_cubit.dart
│   │  └─ SignUpCubit class
│   │     ├─ State: SignUpState
│   │     └─ Method: signUp()
│   │
│   └─ signup_state.dart
│      └─ SignUpState (sealed class)
│         ├─ SignUpInitial
│         ├─ SignUpLoading
│         ├─ SignUpSuccess
│         └─ SignUpError(message)
│
└── view/
    ├─ login_view.dart
    │  ├─ Form with email/password
    │  ├─ BlocListener for navigation
    │  └─ BlocBuilder for UI state
    │
    └─ signup_view.dart
       ├─ Form with user details
       ├─ BlocListener for success/error
       └─ BlocBuilder for loading state
```

## Core Layer Structure

```
core/
├── config/
│   ├─ constants.dart
│   │  ├─ AppConstants
│   │  │  ├─ companyEmailDomain
│   │  │  ├─ Firestore collection names
│   │  │  └─ Pagination limits
│   │  │
│   │  ├─ UserRole enum
│   │  │  ├─ admin, hr, manager, employee
│   │  │  └─ canAssignTasks list
│   │  │
│   │  ├─ TaskStatus enum
│   │  │  ├─ pending, in_progress, done
│   │  │  └─ all statuses list
│   │  │
│   │  └─ ValidationPatterns
│   │     ├─ emailRegex
│   │     ├─ uppercaseRegex
│   │     └─ digitRegex
│   │
│   └─ firebase_init.dart
│      └─ FirebaseConfig initialization
│
├── theme/
│   ├─ app_colors.dart
│   │  ├─ Light theme colors
│   │  ├─ Dark theme colors
│   │  └─ Common colors (error, success)
│   │
│   └─ app_theme.dart
│      ├─ ThemeData configuration
│      ├─ InputDecorationTheme
│      ├─ ElevatedButtonTheme
│      └─ Typography
│
└── utils/
    ├─ validators.dart
    │  ├─ validateEmail()
    │  ├─ validatePassword()
    │  ├─ validatePhoneNumber()
    │  └─ validateName()
    │
    ├─ extensions.dart
    │  ├─ DateTime extensions
    │  │  ├─ toReadableString()
    │  │  ├─ toShortDate()
    │  │  └─ isToday getter
    │  │
    │  ├─ Timestamp extensions
    │  │  ├─ toDateTime()
    │  │  └─ toReadableString()
    │  │
    │  └─ String extensions
    │     ├─ capitalize()
    │     └─ getInitials()
    │
    └─ app_exceptions.dart
       ├─ AppException class
       ├─ message, code, originalException
       └─ Firebase error mapping
```

## State Management Flow Diagram

```
┌─────────────────────────────────────────────────────────┐
│ Cubit LIFECYCLE                                         │
├─────────────────────────────────────────────────────────┤
│                                                         │
│ BlocProvider.create()                                   │
│   ↓                                                     │
│ Cubit.__init__()                                        │
│   ├─ Initialize state: const MyState()                  │
│   ├─ Setup streams (if any)                             │
│   └─ Auto-subscribe to service streams                  │
│   ↓                                                     │
│ Method Calls (emit state changes)                       │
│   ├─ emit(State Loading)                                │
│   ├─ await service.operation()                          │
│   ├─ emit(State Success/Error)                          │
│   └─ BlocBuilder rebuilds UI                            │
│   ↓                                                     │
│ close()                                                 │
│   ├─ Cancel stream subscriptions                        │
│   └─ Release resources                                  │
│                                                         │
└─────────────────────────────────────────────────────────┘
```

## Performance Optimization Points

```
┌─────────────────────────────────────────────┐
│ Performance Considerations                  │
├─────────────────────────────────────────────┤
│                                             │
│ ✓ Equatable for state comparison            │
│   └─ Prevents unnecessary rebuilds          │
│                                             │
│ ✓ BlocBuilder over BlocConsumer            │
│   └─ Only rebuilds on state change         │
│                                             │
│ ✓ Stream pagination with limits             │
│   └─ Firestore.limit(50) instead of all    │
│                                             │
│ ✓ StreamSubscription cleanup                │
│   └─ Prevents memory leaks                 │
│                                             │
│ ✓ Immutable models with const              │
│   └─ Dart optimizations                    │
│                                             │
│ ✓ Separation of concerns                   │
│   └─ Each layer testable independently     │
│                                             │
└─────────────────────────────────────────────┘
```

## Testing Strategy

```
┌──────────────────────────────────────────────┐
│ Testing Pyramid                              │
├──────────────────────────────────────────────┤
│                   ▲                          │
│                  / \                        │
│                 /   \                       │
│                / E2E \                      │
│               /Tests  \         (1)         │
│              /________\                     │
│             /          \                    │
│            /  Widget   \                    │
│           /   Tests     \    (15%)          │
│          /______________\                   │
│         /                \                  │
│        /   Unit Tests     \                 │
│       /   (Services &      \  (84%)        │
│      /     Cubits)          \              │
│     /____________________\                  │
│                                             │
│ Unit Tests:                                 │
│   ├─ Service mocking Firestore             │
│   ├─ Cubit with mock services              │
│   └─ State equality with Equatable         │
│                                             │
│ Widget Tests:                               │
│   ├─ View with mock Cubits                 │
│   └─ UI state rendering                    │
│                                             │
│ E2E Tests:                                  │
│   ├─ Full app flow                         │
│   └─ Real Firebase integration             │
│                                             │
└──────────────────────────────────────────────┘
```

## Common Error Scenarios

```
┌───────────────────────────────────────────────────┐
│ Error Handling Flow                               │
├───────────────────────────────────────────────────┤
│                                                   │
│ try {                                             │
│   await service.operation()     ← Call fails     │
│ } catch (e) {                                     │
│   throw AppException(            ← Wrap with app │
│     message: user message         │ exception     │
│     code: error code              │               │
│     originalException: e          │               │
│   )                               ↓               │
│ }                                                 │
│   ↓                                               │
│ catch (e) {                                       │
│   emit(state.copyWith(           ← Update state │
│     errorMessage: e.toString()                   │
│   ))                                              │
│ }                                                 │
│   ↓                                               │
│ BlocListener rebuilds            ← Show to user │
│   {                                               │
│     SnackBar(content: Text(                      │
│       state.errorMessage         ← User message │
│     ))                                            │
│   }                                               │
│                                                   │
└───────────────────────────────────────────────────┘
```

This visual guide complements the text documentation in the README files.
