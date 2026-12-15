import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../models/tv_device.dart';
import '../services/generic_tv_service.dart';
import '../services/tv_service_factory.dart';
import '../utils/app_logger.dart';
import '../utils/app_preferences.dart';
import '../widgets/apps_card.dart';
import '../widgets/connection_card.dart';
import '../widgets/control_buttons_card.dart';
import '../widgets/dpad_card.dart';
import '../widgets/hid_keyboard_card.dart';
import '../widgets/media_controls_card.dart';
import '../widgets/remote_button.dart';
import '../widgets/remote_card.dart';
import '../widgets/text_input_card.dart';
import 'keyboard_screen.dart';
import 'yaml_viewer_screen.dart';

class RemoteControlScreen extends StatefulWidget {
  const RemoteControlScreen({super.key});

  @override
  State<RemoteControlScreen> createState() => _RemoteControlScreenState();
}

class _RemoteControlScreenState extends State<RemoteControlScreen> {
  final TextEditingController _ipController = TextEditingController();
  GenericTVService? _tvService;
  bool _isConnected = false;
  String _statusMessage = 'Not connected';
  String _tvName = '';
  bool _isScanning = false;
  List<TVDevice> _discoveredTVs = [];

  // TV Brand selection
  String? _selectedBrand;
  List<String> _availableBrands = [];
  bool _isLoadingBrands = true;

  @override
  void initState() {
    super.initState();
    _loadAvailableBrands();
  }

  @override
  void dispose() {
    // Drop the service from the factory cache too — disposing it while the
    // cache still holds it would hand the next caller a closed socket.
    final brand = _selectedBrand;
    if (brand != null) {
      TVServiceFactory.disposeService(brand);
    }
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _loadAvailableBrands() async {
    try {
      final brands = await TVServiceFactory.getSupportedBrands();
      setState(() {
        _availableBrands = brands;
        _isLoadingBrands = false;
      });

      // Load last used TV configuration
      if (AppPreferences.hasSavedTV()) {
        final lastBrand = AppPreferences.getLastTVBrand()!;
        final lastIP = AppPreferences.getLastTVIP()!;
        final lastName = AppPreferences.getLastTVName();

        if (brands.contains(lastBrand)) {
          setState(() {
            _selectedBrand = lastBrand;
            _ipController.text = lastIP;
            if (lastName != null) {
              _tvName = lastName;
            }
            _statusMessage = 'Loaded last used: ${lastBrand.toUpperCase()}';
          });

          // Initialize the service
          await _onBrandChanged(lastBrand);

          // Show option to reconnect
          _showReconnectDialog(lastBrand, lastIP);
          return;
        }
      }

      // No saved config, use first brand
      if (brands.isNotEmpty) {
        setState(() {
          _selectedBrand = brands.first;
        });
        _onBrandChanged(brands.first);
      }
    } catch (e) {
      logger.e('Failed to load TV brands', error: e);
      setState(() {
        _isLoadingBrands = false;
        _statusMessage = 'Failed to load TV configurations';
      });
    }
  }

  void _showReconnectDialog(String brand, String ip) {
    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reconnect to Last TV?'),
          content: Text(
            'Would you like to reconnect to:\n\n'
            'Brand: ${brand.toUpperCase()}\n'
            'IP: $ip',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Not Now'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                _connectToTV(ip);
              },
              child: const Text('Connect'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _onBrandChanged(String brand) async {
    setState(() {
      _selectedBrand = brand;
      _statusMessage = 'Loading ${brand.toUpperCase()} configuration...';
    });

    try {
      final service = await TVServiceFactory.createService(brand);
      _setupTVService(service);
      setState(() {
        _statusMessage = 'Ready to connect to ${brand.toUpperCase()} TV';
      });
    } catch (e) {
      logger.e('Failed to load $brand service', error: e);
      setState(() {
        _statusMessage = 'Error loading $brand configuration';
      });
    }
  }

  void _setupTVService(GenericTVService service) {
    _tvService = service;

    service.onStatusChanged = (message) {
      setState(() {
        _statusMessage = message;
      });
    };

    service.onConnectionChanged = (connected) {
      setState(() {
        _isConnected = connected;
      });
    };
  }

  Future<void> scanForTVs() async {
    if (_tvService == null) {
      setState(() {
        _statusMessage = 'Please select a TV brand first';
      });
      return;
    }

    setState(() {
      _isScanning = true;
      _discoveredTVs.clear();
      _statusMessage = 'Scanning network for TVs...';
    });

    _discoveredTVs = await _tvService!.scanForTVs((progress) {
      setState(() {
        _statusMessage = progress;
      });
    });

    setState(() {
      _isScanning = false;
      if (_discoveredTVs.isEmpty) {
        _statusMessage = 'No TVs found. Try manual IP entry.';
      } else {
        _statusMessage = 'Found ${_discoveredTVs.length} TV(s)';
      }
    });

    if (_discoveredTVs.isNotEmpty) {
      _showTVSelectionDialog();
    }
  }

  void _showTVSelectionDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Select ${_selectedBrand?.toUpperCase() ?? 'TV'}'),
        content: SizedBox(
          width: double.maxFinite,
          child: _discoveredTVs.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No TVs found.\n\nMake sure your TV is on and connected to the same WiFi network.',
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: _discoveredTVs.length,
                  itemBuilder: (context, index) {
                    final tv = _discoveredTVs[index];
                    return ListTile(
                      leading: const Icon(Icons.tv, color: Colors.blue),
                      title: Text(tv.name),
                      subtitle: Text('${tv.ipAddress}:${tv.port}'),
                      trailing: const Icon(Icons.arrow_forward),
                      onTap: () {
                        _ipController.text = tv.ipAddress;
                        Navigator.pop(context);
                        _connectToTV(tv.ipAddress);
                      },
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (_discoveredTVs.isEmpty)
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                scanForTVs();
              },
              child: const Text('Scan Again'),
            ),
        ],
      ),
    );
  }

  Future<void> _connectToTV(String ipAddress) async {
    if (_tvService == null) {
      setState(() {
        _statusMessage = 'Please select a TV brand first';
      });
      return;
    }

    setState(() {
      _tvName = '${_selectedBrand?.toUpperCase() ?? 'TV'} ($ipAddress)';
    });
    await _tvService!.connectToTV(ipAddress, _tvName);

    // Save successful connection
    if (_tvService!.isConnected) {
      await AppPreferences.saveLastTV(
        brand: _selectedBrand!,
        ipAddress: ipAddress,
        tvName: _tvName,
      );
    }
  }

  void _disconnectFromTV() {
    _tvService?.disconnect();
    setState(() {
      _tvName = '';
    });
  }

  void _sendKey(String key) {
    _tvService?.sendKey(key);
  }

  /// Sends [text] through the TV's own input method. Only the TV's own fields
  /// (its search, the browser) see this.
  void _sendText(String text) {
    _deliverText(text, () => _tvService?.sendText(text), 'Sent text: $text');
  }

  /// Types [text] as individual remote keys, which is what reaches the search
  /// box inside Netflix, Disney+ and other apps that own their text field.
  void _sendTextAsKeys(String text) {
    _deliverText(
      text,
      () => _tvService?.sendTextAsKeys(text),
      'Typing "$text" key by key...',
    );
  }

  void _deliverText(String text, VoidCallback send, String confirmation) {
    try {
      send();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(confirmation),
          duration: const Duration(milliseconds: 1200),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.orange),
      );
    }
  }

  /// Whether the connected TV can launch apps at all. Unknown before a brand
  /// is selected, in which case the card is shown rather than hidden.
  bool get _supportsApps => _tvService?.config.features.supportsApps ?? true;

  Future<void> _openApp(String tvAppName) async {
    try {
      await _tvService?.openApp(tvAppName);
    } catch (e) {
      logger.e('Failed to open $tvAppName', error: e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open $tvAppName: $e'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  void _showTextInputDialog() {
    final textController = TextEditingController();

    void typeAsKeys() {
      if (textController.text.isEmpty) return;
      _sendTextAsKeys(textController.text);
      Navigator.pop(context);
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Type Text'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textController,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Enter search text...',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => typeAsKeys(),
            ),
            const SizedBox(height: 12),
            const Text(
              'Key by key works inside app search boxes (Netflix, Disney+). '
              'TV keyboard only works where the TV owns the field.',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (textController.text.isEmpty) return;
              _sendText(textController.text);
              Navigator.pop(context);
            },
            child: const Text('TV keyboard'),
          ),
          ElevatedButton(
            onPressed: typeAsKeys,
            child: const Text('Key by key'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBrowser({String? url}) async {
    try {
      await _tvService?.openBrowser(url: url);
    } catch (e) {
      logger.e('Failed to open browser', error: e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open the browser: $e'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  void _showBrowserDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Browser'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Enter URL (optional)',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) {
            final value = controller.text.trim();
            _openBrowser(url: value.isEmpty ? null : value);
            Navigator.pop(ctx);
          },
        ),
        actions: [
          TextButton(
            onPressed: () {
              _openBrowser(); // No URL -> just launch
              Navigator.pop(ctx);
            },
            child: const Text('Just Open'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();
              _openBrowser(url: value.isEmpty ? null : value);
              Navigator.pop(ctx);
            },
            child: const Text('Launch'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Show loading screen while brands are loading
    if (_isLoadingBrands) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 24),
              Text(
                'Loading TV Configurations...',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Totalmote - Universal TV Remote'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.code),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const YamlViewerScreen(),
                ),
              );
            },
            tooltip: 'View YAML Config',
          ),
          if (AppPreferences.hasSavedTV() && !_isConnected)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await AppPreferences.clearLastTV();
                setState(() {
                  _statusMessage = 'Cleared saved TV configuration';
                });
              },
              tooltip: 'Forget Last TV',
            ),
          if (_isConnected)
            IconButton(
              icon: const Icon(Icons.power_settings_new),
              onPressed: _disconnectFromTV,
              tooltip: 'Disconnect',
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 16,
          children: [
            // ── Setup: pick the brand, then reach the TV ──────────────────
            _buildBrandSelector(),
            ConnectionCard(
              ipController: _ipController,
              isConnected: _isConnected,
              isScanning: _isScanning,
              statusMessage: _statusMessage,
              tvName: _tvName,
              onScan: scanForTVs,
              onConnect: () => _connectToTV(_ipController.text),
              onDisconnect: _disconnectFromTV,
            ),

            // ── Primary controls: power, navigation, volume ───────────────
            RemoteButton(
              icon: Icons.power_settings_new,
              label: 'Power',
              onPressed: () => _sendKey('power'),
              size: 70,
              color: AppColors.danger,
            ),
            DPadCard(onSendKey: _sendKey),
            ControlButtonsCard(onSendKey: _sendKey),

            // ── Playback and apps ─────────────────────────────────────────
            MediaControlsCard(onSendKey: _sendKey),
            if (_supportsApps)
              AppsCard(onOpenApp: _openApp)
            else
              const RemoteCard(
                title: 'Streaming Apps',
                children: [
                  Text(
                    'This TV cannot launch apps over the network. Use the '
                    'D-pad to reach them on the TV itself.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),

            // ── Typing tools, least used, so they sit at the bottom ───────
            TextInputCard(onShowDialog: _showTextInputDialog),
            // Last because it is the fallback: it only matters for apps that
            // discard what the remote protocol sends.
            const HidKeyboardCard(),
            _buildActionButton(
              icon: Icons.keyboard,
              label: 'Open Keyboard',
              color: AppColors.keyboard,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => KeyboardScreen(onSendKey: _sendKey),
                ),
              ),
            ),
            _buildActionButton(
              icon: Icons.public,
              label: 'Open Browser',
              color: AppColors.browser,
              onPressed: _showBrowserDialog,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandSelector() {
    return RemoteCard(
      crossAxisAlignment: CrossAxisAlignment.start,
      title: 'TV Brand',
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selectedBrand,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.tv),
            hintText: 'Select TV Brand',
          ),
          items: _availableBrands.map((brand) {
            return DropdownMenuItem(
              value: brand,
              child: Text(brand.toUpperCase()),
            );
          }).toList(),
          onChanged: _isConnected
              ? null
              : (value) {
                  if (value != null) {
                    _onBrandChanged(value);
                  }
                },
        ),
      ],
    );
  }

  /// Full-width button used by the typing tools at the bottom of the remote.
  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _isConnected ? onPressed : null,
        icon: Icon(icon),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 56),
          backgroundColor: color,
        ),
      ),
    );
  }
}
