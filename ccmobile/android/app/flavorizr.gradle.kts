import com.android.build.api.dsl.ApplicationExtension

// Product flavors (written by flutter_flavorizr; uses the current AGP DSL).
extensions.configure<ApplicationExtension> {
    flavorDimensions += "app"
    productFlavors {
        create("messenger") {
            dimension = "app"
            applicationId = "com.edhost.chitchat"
            versionCode = 35
            versionName = "2.2.15"
            resValue(type = "string", name = "app_name", value = "ChitChat")
        }
        create("business") {
            dimension = "app"
            applicationId = "com.edhost.chitchatbusiness"
            versionCode = 35
            versionName = "1.4.15"
            resValue(type = "string", name = "app_name", value = "ChitChat Business")
        }
    }
    buildFeatures.resValues = true
}
