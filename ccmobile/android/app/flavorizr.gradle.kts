import com.android.build.api.dsl.ApplicationExtension

// Product flavors (written by flutter_flavorizr; uses the current AGP DSL).
extensions.configure<ApplicationExtension> {
    flavorDimensions += "app"
    productFlavors {
        create("messenger") {
            dimension = "app"
            applicationId = "com.edhost.chitchat"
            versionCode = 34
            versionName = "2.2.14"
            resValue(type = "string", name = "app_name", value = "ChitChat")
        }
        create("business") {
            dimension = "app"
            applicationId = "com.edhost.chitchatbusiness"
            versionCode = 34
            versionName = "1.4.14"
            resValue(type = "string", name = "app_name", value = "ChitChat Business")
        }
    }
    buildFeatures.resValues = true
}
