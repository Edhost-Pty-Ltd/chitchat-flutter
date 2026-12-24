import com.android.build.gradle.AppExtension

val android = project.extensions.getByType(AppExtension::class.java)

android.apply {
    flavorDimensions("app")

    productFlavors {
        create("messenger") {
            dimension = "app"
            applicationId = "com.edhost.chitchat"
            versionCode = 31
            versionName = "2.2.11"
            resValue(type = "string", name = "app_name", value = "ChitChat")
        }
        create("business") {
            dimension = "app"
            applicationId = "com.edhost.chitchatbusiness"
            versionCode = 31
            versionName = "1.4.11"
            resValue(type = "string", name = "app_name", value = "ChitChat Business")
        }
    }

    buildFeatures.resValues = true
}