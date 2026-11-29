
// AmllyEdit Pad: dışa aktarma motoru (Media3 Transformer).
// Sürüm, video_player'ın kullandığı ExoPlayer ile aynı tutulur; bütün media3 modülleri bu sürüme hizalanır.
val media3Version = "1.9.2"
dependencies {
    implementation("androidx.media3:media3-transformer:$media3Version")
    implementation("androidx.media3:media3-effect:$media3Version")
    implementation("androidx.media3:media3-common:$media3Version")
}
configurations.all {
    resolutionStrategy.eachDependency {
        if (requested.group == "androidx.media3") useVersion(media3Version)
    }
}
