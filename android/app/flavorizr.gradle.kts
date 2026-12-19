import com.android.build.gradle.AppExtension

val android = project.extensions.getByType(AppExtension::class.java)

android.apply {
    flavorDimensions("app")

    productFlavors {
        create("messenger") {
            dimension = "app"
            applicationId = "com.edhost.chitchat"
            versionCode = 26
            versionName = "2.2.4"
            resValue(type = "string", name = "app_name", value = "ChitChat")
        }
        create("business") {
            dimension = "app"
            applicationId = "com.edhost.chitchatbusiness"
            versionCode =22
            versionName = "1.4.8"
            resValue(type = "string", name = "app_name", value = "ChitChat Business")
        }
    }

    buildFeatures.resValues = true
}