import com.android.build.gradle.AppExtension

val android = project.extensions.getByType(AppExtension::class.java)

android.apply {
    flavorDimensions("app")

    productFlavors {
        create("messenger") {
            dimension = "app"
            applicationId = "com.edhost.chitchat"
            versionCode = 33
            versionName = "2.2.13"
            resValue(type = "string", name = "app_name", value = "ChitChat")
        }
        create("business") {
            dimension = "app"
            applicationId = "com.edhost.chitchatbusiness"
            versionCode = 33
            versionName = "1.4.13"
            resValue(type = "string", name = "app_name", value = "ChitChat Business")
        }
    }

    buildFeatures.resValues = true
}