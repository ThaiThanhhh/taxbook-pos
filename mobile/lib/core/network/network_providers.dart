import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/data/token_storage.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'network_providers.g.dart';

@Riverpod(keepAlive: true)
TokenStorage tokenStorage(Ref ref) =>
    AuthTokenStorage(allowFakeAuth: ref.watch(appEnvProvider).useFakeAuth);

@Riverpod(keepAlive: true)
ApiClient apiClient(Ref ref) {
  final client = ApiClient(
    env: ref.watch(appEnvProvider),
    tokenStorage: ref.watch(tokenStorageProvider),
    // Đọc controller lúc cần (không watch) để không tạo vòng phụ thuộc.
    scopedRefresher: (session) => ref
        .read(authControllerProvider.notifier)
        .refreshTokens(loginId: session.loginId, access: session.access),
  );
  ref.onDispose(client.dio.close);
  return client;
}
