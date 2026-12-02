# MVVM + Cubit Architecture Quick Reference

## File Structure Template for New Features

```
features/my_feature/
├── model/
│   └── my_model.dart           # Data class with Equatable
├── service/
│   └── my_service.dart         # Business logic & API calls
├── cubit/
│   ├── my_cubit.dart          # State management
│   └── my_state.dart          # State definition
└── view/
    └── my_view.dart           # UI component
```

## Layer Responsibilities

### Model Layer
```dart
import 'package:equatable/equatable.dart';

class MyModel extends Equatable {
  final String id;
  final String name;

  const MyModel({
    required this.id,
    required this.name,
  });

  // Serialization
  factory MyModel.fromJson(Map<String, dynamic> json) { ... }
  Map<String, dynamic> toJson() { ... }

  // Comparison
  @override
  List<Object?> get props => [id, name];
}
```

### Service Layer
```dart
class MyService {
  // Constructor injection
  MyService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  // Real-time streams
  Stream<List<MyModel>> watchMyModels() {
    return _firestore
        .collection('my_collection')
        .snapshots()
        .map((snap) => snap.docs.map((d) => MyModel.fromJson(d.data())).toList())
        .handleError((e) => throw AppException(message: 'Error: $e'));
  }

  // One-time operations
  Future<void> createModel(MyModel model) async {
    try {
      await _firestore.collection('my_collection').add(model.toJson());
    } catch (e) {
      throw AppException(message: 'Failed: $e', originalException: e);
    }
  }
}
```

### State Layer
```dart
part of 'my_cubit.dart';

class MyState extends Equatable {
  final bool isLoading;
  final List<MyModel> models;
  final String? errorMessage;

  const MyState({
    this.isLoading = true,
    this.models = const [],
    this.errorMessage,
  });

  MyState copyWith({
    bool? isLoading,
    List<MyModel>? models,
    String? errorMessage,
  }) {
    return MyState(
      isLoading: isLoading ?? this.isLoading,
      models: models ?? this.models,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [isLoading, models, errorMessage];
}
```

### Cubit Layer
```dart
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

part 'my_state.dart';

class MyCubit extends Cubit<MyState> {
  final MyService myService;
  StreamSubscription<List<MyModel>>? _subscription;

  MyCubit({required this.myService}) : super(const MyState()) {
    _startListening();
  }

  void _startListening() {
    _subscription?.cancel();
    _subscription = myService.watchMyModels().listen(
      (models) => emit(state.copyWith(isLoading: false, models: models)),
      onError: (e) => emit(state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      )),
    );
  }

  Future<void> createModel(MyModel model) async {
    try {
      await myService.createModel(model);
      clearError();
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  void clearError() => emit(state.copyWith(errorMessage: null));

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
```

### View Layer
```dart
class MyView extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => MyCubit(myService: MyService()),
      child: BlocListener<MyCubit, MyState>(
        // Side effects: navigation, snackbars, dialogs
        listener: (context, state) {
          if (state.errorMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.errorMessage!)),
            );
            context.read<MyCubit>().clearError();
          }
        },
        // Rebuild UI based on state
        child: BlocBuilder<MyCubit, MyState>(
          builder: (context, state) {
            if (state.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              children: state.models
                  .map((model) => ListTile(title: Text(model.name)))
                  .toList(),
            );
          },
        ),
      ),
    );
  }
}
```

## Data Flow Diagram

```
View (UI)
  ↓ (dispatch action)
Cubit (state management)
  ↓ (calls)
Service (business logic)
  ↓ (API/DB call)
Firestore / Firebase
  ↓ (returns data/stream)
Service (transforms data)
  ↓ (returns)
Cubit (emits state)
  ↓ (state change)
View (rebuilds)
```

## Common Patterns

### 1. Real-time Streaming
```dart
// In service
Stream<List<MyModel>> watchModels() {
  return _firestore.collection('my_collection')
      .snapshots()
      .map((snap) => snap.docs.map((d) => MyModel.fromDoc(d)).toList());
}

// In cubit
_subscription = myService.watchModels().listen(
  (models) => emit(state.copyWith(models: models, isLoading: false)),
  onError: (e) => emit(state.copyWith(errorMessage: e.toString())),
);
```

### 2. Error Handling
```dart
// In service
try {
  await operation();
} catch (e) {
  throw AppException(
    message: 'User-friendly message',
    code: 'ERROR_CODE',
    originalException: e,
  );
}

// In cubit
try {
  await myService.operation();
  clearError();
} catch (e) {
  emit(state.copyWith(errorMessage: e.toString()));
}
```

### 3. Form Validation
```dart
// In view
TextFormField(
  validator: (value) => Validators.validateEmail(value),
)

// In utils/validators.dart
static String? validateEmail(String? value) {
  if (value?.isEmpty ?? true) return 'Email is required';
  if (!ValidationPatterns.emailRegex.hasMatch(value!)) return 'Invalid email';
  return null;
}
```

### 4. Cleanup on Dispose
```dart
@override
Future<void> close() async {
  await _subscription?.cancel();
  // Clean up other resources
  return super.close();
}
```

## Performance Optimization Tips

1. **Use copyWith** for immutable state updates
2. **BlocListener** only for side effects, not UI rebuilds
3. **BlocBuilder** for UI that depends on state
4. **Equatable** prevents unnecessary rebuilds
5. **StreamSubscription.cancel()** in close() method
6. **Limit** stream results with pagination
7. **Separate concerns** between cubits for independent updates

## Testing Guidelines

```dart
// Unit test for service
test('createModel should call firestore', () async {
  final mockFirestore = MockFirebaseFirestore();
  final service = MyService(firestore: mockFirestore);
  
  await service.createModel(myModel);
  
  verify(mockFirestore.collection('my_collection').add(any)).called(1);
});

// Unit test for cubit
test('emits [Loading, Success] when createModel succeeds', () async {
  final mockService = MockMyService();
  when(mockService.createModel(any)).thenAnswer((_) async {});
  
  final cubit = MyCubit(myService: mockService);
  
  expect(
    cubit.stream,
    emitsInOrder([
      isA<MyState>().having((s) => s.isLoading, 'isLoading', false),
    ]),
  );
});
```

## Common Mistakes to Avoid

❌ **DON'T**: Put business logic in View  
✅ **DO**: Move it to Service

❌ **DON'T**: Make Service depend on UI  
✅ **DO**: Inject dependencies via constructor

❌ **DON'T**: Forget to cancel StreamSubscriptions  
✅ **DO**: Cancel in close() method

❌ **DON'T**: Emit same state multiple times  
✅ **DO**: Use Equatable to prevent rebuilds

❌ **DON'T**: Use magic strings  
✅ **DO**: Use constants

❌ **DON'T**: Handle navigation in Cubit  
✅ **DO**: Use BlocListener for navigation

## Useful Commands

```bash
# Generate Equatable
flutter packages pub run build_runner build

# Watch for changes
flutter packages pub run build_runner watch

# Run tests
flutter test

# Run tests with coverage
flutter test --coverage
```

## Resources

- [Bloc Library Documentation](https://bloclibrary.dev)
- [Firebase Flutter Documentation](https://firebase.flutter.dev)
- [Clean Architecture in Flutter](https://resocoder.com/flutter-clean-architecture)
- [MVVM Pattern](https://en.wikipedia.org/wiki/Model%E2%80%93view%E2%80%93viewmodel)
