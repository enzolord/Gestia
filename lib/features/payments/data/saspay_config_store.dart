import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/domain/saspay_config.dart';

/// Coffre clé/valeur pour les secrets de l'appareil. Interface pour que les
/// tests n'aient pas besoin du coffre du système.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Coffre du système d'exploitation (Keychain, Keystore, libsecret, DPAPI).
class PlatformSecretStore implements SecretStore {
  const PlatformSecretStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Exception {
      // Coffre indisponible (tests, session Linux sans trousseau) : on
      // retombe sur l'opérateur simulé plutôt que de bloquer la caisse.
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Coffre en mémoire, pour les tests.
class InMemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Lecture et écriture des réglages SasPay dans le coffre de l'appareil.
/// Rien n'est écrit en base : les réglages ne quittent pas l'appareil.
class SasPayConfigStore {
  const SasPayConfigStore(this._secrets);

  final SecretStore _secrets;

  static const _secretKey = 'saspay.secret_key';
  static const _email = 'saspay.contact_email';
  static const _feeMode = 'saspay.fee_mode';
  static const _channel = 'mobile_money.channel';

  /// Mode d'encaissement choisi ; à défaut, SasPay si une clé existe,
  /// sinon démonstration.
  Future<MobileMoneyChannel> loadChannel() async {
    final saved = await _secrets.read(_channel);
    for (final channel in MobileMoneyChannel.values) {
      if (channel.name == saved) return channel;
    }
    return await load() != null
        ? MobileMoneyChannel.sasPay
        : MobileMoneyChannel.demo;
  }

  Future<void> saveChannel(MobileMoneyChannel channel) =>
      _secrets.write(_channel, channel.name);

  Future<SasPayConfig?> load() async {
    final key = await _secrets.read(_secretKey);
    final email = await _secrets.read(_email);
    if (key == null || key.isEmpty || email == null) return null;
    final feeMode = await _secrets.read(_feeMode);
    return SasPayConfig(
      secretKey: key,
      contactEmail: email,
      feeMode: SasPayFeeMode.values.firstWhere(
        (m) => m.name == feeMode,
        orElse: () => SasPayFeeMode.deducted,
      ),
    );
  }

  Future<void> save(SasPayConfig config) async {
    await _secrets.write(_secretKey, config.secretKey.trim());
    await _secrets.write(_email, config.contactEmail.trim());
    await _secrets.write(_feeMode, config.feeMode.name);
  }

  Future<void> clear() async {
    await _secrets.delete(_secretKey);
    await _secrets.delete(_email);
    await _secrets.delete(_feeMode);
  }
}
