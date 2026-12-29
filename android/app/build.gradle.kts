import java.util.Properties

// Firma di rilascio: android/key.properties (creato dalla CI dai Secrets di GitHub, mai committato).
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.milanacproclub.milanac"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // I promemoria programmati sul telefono (flutter_local_notifications) usano le API
        // java.time anche sugli Android più vecchi.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.milanacproclub.milanac"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        // Con -Pmilanac.codicePlay=N il codice per Google Play, che vuole numeri che crescono piano
        // (release-android.yml). L'app continua a mostrare e a usare il numero con data e ora.
        versionCode = (project.findProperty("milanac.codicePlay") as String?)?.toInt()
            ?: flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Chiave di prova fissa (password "android", come quella di debug): è nel repository,
        // quindi pubblica. Si usa solo senza la chiave privata (sviluppo locale, CI senza i
        // secret ANDROID_KEYSTORE_*): così ogni nuovo APK si installa sopra quello vecchio.
        create("prova") {
            storeFile = file("apk-di-prova.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        create("release") {
            if (keystoreProperties.isNotEmpty()) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    // La stanza vocale è solo audio: le estensioni facoltative di Agora (codec video, lip sync,
    // audio spaziale, riconoscimento del volto, effetti...) restano fuori dall'APK, circa 40 MB
    // in meno per architettura. Il nucleo audio (libagora-rtc-sdk) resta.
    packaging {
        jniLibs {
            excludes += setOf("**/libagora_*_extension.so")
            // Con -Pmilanac.compressLibs=true le librerie native si comprimono nell'APK: si
            // scarica in metà spazio (lo usano i due APK di prova, ci.yml). L'App Bundle per
            // Google Play le tiene non compresse: a comprimere il download pensa il negozio.
            useLegacyPackaging = project.findProperty("milanac.compressLibs") == "true"
        }
    }

    buildTypes {
        release {
            // La chiave privata quando c'è android/key.properties (la CI lo scrive dai secret,
            // sia per gli APK di prova sia per l'App Bundle); senza, la chiave di prova.
            signingConfig = if (keystoreProperties.isNotEmpty()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("prova")
            }
        }
    }
}

// La condivisione dello schermo di Agora porta un permesso che Google Play non accetta senza
// un video che la mostri (vedi AndroidManifest.xml): l'app usa solo la voce.
configurations.all {
    exclude(group = "io.agora.rtc", module = "full-screen-sharing")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
