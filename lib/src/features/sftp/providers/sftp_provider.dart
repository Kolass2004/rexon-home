import 'dart:async';
import 'package:flutter_riverpod/legacy.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';
import 'package:rexon_home/src/rust/api/sftp_session.dart';

enum ConnectionStatus { disconnected, connecting, connected, error }

class SftpState {
  final ConnectionStatus status;
  final String? activeHost;
  final String? activeUser;
  final String currentPath;
  final List<FileNode> files;
  final SortBy sortBy;
  final String? errorMessage;
  final List<String> history;

  SftpState({
    this.status = ConnectionStatus.disconnected,
    this.activeHost,
    this.activeUser,
    this.currentPath = '/',
    this.files = const [],
    this.sortBy = SortBy.name,
    this.errorMessage,
    this.history = const ['/'],
  });

  SftpState copyWith({
    ConnectionStatus? status,
    String? activeHost,
    String? activeUser,
    String? currentPath,
    List<FileNode>? files,
    SortBy? sortBy,
    String? errorMessage,
    List<String>? history,
  }) {
    return SftpState(
      status: status ?? this.status,
      activeHost: activeHost ?? this.activeHost,
      activeUser: activeUser ?? this.activeUser,
      currentPath: currentPath ?? this.currentPath,
      files: files ?? this.files,
      sortBy: sortBy ?? this.sortBy,
      errorMessage: errorMessage,
      history: history ?? this.history,
    );
  }
}

class SftpNotifier extends StateNotifier<SftpState> {
  Timer? _keepAliveTimer;

  SftpNotifier() : super(SftpState());

  @override
  void dispose() {
    _keepAliveTimer?.cancel();
    super.dispose();
  }

  void _startKeepAlive() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (state.status == ConnectionStatus.connected) {
        await pingSftp();
      }
    });
  }

  /// Connect to SFTP server with credentials.
  Future<ConnectResult> connect({
    required String host,
    required int port,
    required String username,
    required String password,
  }) async {
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      activeHost: host,
      activeUser: username,
      errorMessage: null,
    );

    final res = await connectSftp(
      host: host,
      port: port,
      username: username,
      password: password,
    );

    if (res.success) {
      final initialPath = res.homeDir.isNotEmpty ? res.homeDir : '/';
      state = state.copyWith(
        status: ConnectionStatus.connected,
        currentPath: initialPath,
        history: [initialPath],
      );
      _startKeepAlive();
      await loadDirectory(initialPath);
    } else {
      state = state.copyWith(
        status: ConnectionStatus.error,
        errorMessage: res.message,
      );
    }

    return res;
  }

  /// Disconnect from remote SFTP server.
  Future<void> disconnect() async {
    _keepAliveTimer?.cancel();
    await disconnectSftp();
    state = SftpState();
  }

  Future<void> loadDirectory(String path) async {
    if (state.status != ConnectionStatus.connected) return;

    try {
      final nodes = await listRemoteDir(path: path, sortBy: state.sortBy);
      state = state.copyWith(
        currentPath: path,
        files: nodes,
        errorMessage: null,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> navigateTo(String path) async {
    final history = List<String>.from(state.history)..add(path);
    state = state.copyWith(history: history);
    await loadDirectory(path);
  }

  Future<void> navigateUp() async {
    final current = state.currentPath;
    if (current == '/' || current.isEmpty) return;

    final parts = current.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      await navigateTo('/');
      return;
    }
    parts.removeLast();
    final parent = '/${parts.join('/')}';
    await navigateTo(parent.isEmpty ? '/' : parent);
  }

  void setSortBy(SortBy sortBy) {
    state = state.copyWith(sortBy: sortBy);
    loadDirectory(state.currentPath);
  }

  Future<bool> createFolder(String folderName) async {
    final safeName = Formatters.sanitizePathSegment(folderName, fallback: '');
    if (safeName.isEmpty) {
      if (mounted) {
        state = state.copyWith(errorMessage: 'Invalid folder name');
      }
      return false;
    }
    final fullPath = state.currentPath.endsWith('/')
        ? '${state.currentPath}$safeName'
        : '${state.currentPath}/$safeName';

    try {
      await createRemoteDir(path: fullPath);
      await loadDirectory(state.currentPath);
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> deleteItem(FileNode item) async {
    try {
      if (item.isDir) {
        await deleteRemoteDir(path: item.path);
      } else {
        await deleteRemoteFile(path: item.path);
      }
      await loadDirectory(state.currentPath);
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> renameItem(FileNode item, String newName) async {
    final safeName = Formatters.sanitizePathSegment(newName, fallback: '');
    if (safeName.isEmpty) {
      if (mounted) state = state.copyWith(errorMessage: 'Invalid name');
      return false;
    }
    final lastSlash = item.path.lastIndexOf('/');
    final parentDir = lastSlash >= 0 ? item.path.substring(0, lastSlash) : '';
    final newPath = parentDir.isEmpty ? '/$safeName' : '$parentDir/$safeName';

    try {
      await renameRemote(oldPath: item.path, newPath: newPath);
      await loadDirectory(state.currentPath);
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> moveItem(FileNode item, String targetDir) async {
    final safeName = Formatters.sanitizePathSegment(item.name);
    final newPath = targetDir.endsWith('/')
        ? '$targetDir$safeName'
        : '$targetDir/$safeName';
    try {
      await renameRemote(oldPath: item.path, newPath: newPath);
      await loadDirectory(state.currentPath);
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> copyItem(FileNode item, String targetDir) async {
    final safeName = Formatters.sanitizePathSegment(item.name);
    final newPath = targetDir.endsWith('/')
        ? '$targetDir$safeName'
        : '$targetDir/$safeName';
    try {
      await copyRemote(srcPath: item.path, dstPath: newPath);
      await loadDirectory(state.currentPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }
}

final sftpProvider = StateNotifierProvider<SftpNotifier, SftpState>((ref) {
  return SftpNotifier();
});

