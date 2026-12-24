enum Flavor {
  messenger,
  business,
}

class F {
  static late final Flavor appFlavor;

  static String get name => appFlavor.name;

  static String get title {
    switch (appFlavor) {
      case Flavor.messenger:
        return 'ChitChat';
      case Flavor.business:
        return 'ChitChat Business';
    }
  }

}
