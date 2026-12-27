import 'package:flutter/material.dart';

import '../models/lock_config.dart';
import '../services/platform_bridge.dart';

class NotificationAppsPickerScreen extends StatefulWidget {
  const NotificationAppsPickerScreen({
    super.key,
    required this.initialConfig,
    this.initialApps,
  });

  final LockConfig initialConfig;
  final List<InstalledAppInfo>? initialApps;

  @override
  State<NotificationAppsPickerScreen> createState() =>
      _NotificationAppsPickerScreenState();
}

class _NotificationAppsPickerScreenState
    extends State<NotificationAppsPickerScreen> {
  static const List<int> _colorChoices = [
    0xFF25D366, // WhatsApp Verde
    0xFFE1306C, // Instagram Rosado
    0xFF1877F2, // Azul
    0xFF26A5E4, // Telegram Celeste
    0xFF00F2EA, // TikTok Cian
    0xFFEA4335, // Gmail Rojo
    0xFFFFB300, // Ámbar / Amarillo
    0xFF9C27B0, // Morado
    0xFFFF7043, // Naranja
    0xFF00FF41, // Matrix Verde
    0xFFFFFFFF, // Blanco
  ];

  final TextEditingController _searchController = TextEditingController();
  late LockConfig _config;
  List<InstalledAppInfo> _apps = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
    if (widget.initialApps != null) {
      _apps = List<InstalledAppInfo>.from(widget.initialApps!);
      _loading = false;
    } else {
      _loadApps();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    final loaded = await PlatformBridge.getInstalledApps();
    if (!mounted) return;
    setState(() {
      _apps = loaded;
      _loading = false;
    });
  }

  Future<void> _toggleAppShield(InstalledAppInfo app, bool enabled) async {
    final updatedApps = _apps
        .map(
          (a) =>
              a.packageName == app.packageName ? a.copyWith(locked: enabled) : a,
        )
        .toList();
    final shieldedPkgs = updatedApps
        .where((a) => a.locked)
        .map((a) => a.packageName)
        .toList();

    final nextConfig = _config.copyWith(
      lockedApps: shieldedPkgs,
      hideNotificationsForLockedApps: shieldedPkgs.isNotEmpty
          ? true
          : _config.hideNotificationsForLockedApps,
    );

    setState(() {
      _apps = updatedApps;
      _config = nextConfig;
    });

    final saved = await PlatformBridge.saveConfig(nextConfig);
    if (mounted) {
      setState(() => _config = saved);
    }
  }

  Future<void> _pickAppColor(InstalledAppInfo app) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101410),
        title: Text('Color para ${app.appName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Este color aparecerá en el punto de la notificación privada (fijo para mensajes, parpadeante para llamadas).',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: _colorChoices.map((colorVal) {
                final selected = app.colorValue == colorVal;
                return GestureDetector(
                  onTap: () => Navigator.of(ctx).pop(colorVal),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Color(colorVal),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? Colors.white : Colors.white24,
                        width: selected ? 3 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(-1),
            child: const Text('Color automático'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );

    if (chosen == null) return;
    final nextColors = Map<String, int>.from(_config.appColors);
    final resolvedColor = chosen == -1 ? app.defaultColorValue : chosen;
    if (chosen == -1) {
      nextColors.remove(app.packageName);
    } else {
      nextColors[app.packageName] = chosen;
    }

    final nextConfig = _config.copyWith(appColors: nextColors);
    setState(() {
      _config = nextConfig;
      _apps = _apps
          .map(
            (a) => a.packageName == app.packageName
                ? a.copyWith(colorValue: resolvedColor)
                : a,
          )
          .toList();
    });

    final saved = await PlatformBridge.saveConfig(nextConfig);
    if (mounted) {
      setState(() => _config = saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_config.matrixColorValue);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _apps
        : _apps
              .where(
                (a) =>
                    a.appName.toLowerCase().contains(q) ||
                    a.packageName.toLowerCase().contains(q),
              )
              .toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_config);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: const Color(0xFF090D09),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_config),
          ),
          title: Text('Notificaciones privadas (${_config.lockedApps.length})'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Buscar app (WhatsApp, Instagram...)',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFF111611),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Text(
                'Elige de qué apps ocultar mensajes y llamadas. Toca el círculo de color para personalizar el punto.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'No se encontraron aplicaciones',
                        style: TextStyle(color: Colors.white54),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Colors.white10),
                      itemBuilder: (context, index) {
                        final app = filtered[index];
                        return ListTile(
                          leading: app.iconBytes != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.memory(
                                    app.iconBytes!,
                                    width: 38,
                                    height: 38,
                                    gaplessPlayback: true,
                                  ),
                                )
                              : const CircleAvatar(
                                  backgroundColor: Color(0xFF1A221A),
                                  child: Icon(Icons.apps, size: 20),
                                ),
                          title: Text(
                            app.appName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            app.locked
                                ? 'Notificaciones y llamadas ocultas'
                                : app.packageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: app.locked
                                  ? Color(app.colorValue)
                                  : Colors.white38,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: () => _pickAppColor(app),
                                child: Tooltip(
                                  message: 'Cambiar color de notificación',
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      color: Color(app.colorValue),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white38,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Switch(
                                value: app.locked,
                                activeThumbColor: accent,
                                onChanged: (val) => _toggleAppShield(app, val),
                              ),
                            ],
                          ),
                          onTap: () => _toggleAppShield(app, !app.locked),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
