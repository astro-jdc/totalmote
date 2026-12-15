import java.io.FileInputStream
import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    // Kotlin support ships inside AGP 9; applying kotlin-android as well
    // fails with "extension already registered with that name".
    id("dev.flutter.flutter-gradle-plugin")
}

// Load signing credentials from key.properties (local) or environment variables (CI).
// key.properties is gitignored — never commit it.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        load(FileInputStream(keystorePropertiesFile))
    }
}

fun keystoreProp(name: String): String =
    keystoreProperties.getProperty(name) ?: System.getenv(name) ?: ""

android {
    namespace = "com.totalmote.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            keyAlias     = keystoreProp("keyAlias")
            keyPassword  = keystoreProp("keyPassword")
            storeFile    = keystoreProp("storeFile").takeIf { it.isNotEmpty() }?.let { file(it) }
            storePassword = keystoreProp("storePassword")
        }
    }

    defaultConfig {
        // Lo que se PUBLICA en las tiendas. El código (MainActivity, R,
        // BuildConfig) vive en `namespace` = com.totalmote.app, que en AGP
        // puede diferir del applicationId: así el paquete publicado coincide
        // con Apple y Play (com.jdc.totalmote) sin mover el código Kotlin.
        applicationId = "com.jdc.totalmote"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Flavors por entorno. dev es OTRA app en las tiendas
    // (com.jdc.totalmote.dev), para que una build de develop no pise la de
    // producción. Build con: flutter build ... --flavor dev | prod
    flavorDimensions += "env"
    productFlavors {
        create("prod") {
            dimension = "env"
            // applicationId = com.jdc.totalmote (hereda del defaultConfig)
        }
        create("dev") {
            dimension = "env"
            applicationIdSuffix = ".dev" // -> com.jdc.totalmote.dev
            versionNameSuffix = "-dev"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// AGP 9 removed the kotlinOptions block; the Kotlin toolchain is configured
// through its own extension now.
kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // ContextCompat / ActivityCompat, for the runtime BLUETOOTH_CONNECT request.
    implementation("androidx.core:core-ktx:1.13.1")
}
