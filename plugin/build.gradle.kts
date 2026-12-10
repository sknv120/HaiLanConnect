plugins {
    java
    id("com.gradleup.shadow") version "8.3.6"
}

group = "com.lianjie"
version = "1.0.0"

java {
    toolchain {
        languageVersion.set(JavaLanguageVersion.of(21))
    }
}

repositories {
    mavenCentral()
    maven("https://repo.papermc.io/repository/maven-public/")
    maven("https://jitpack.io")
}

dependencies {
    compileOnly("io.papermc.paper:paper-api:1.21.4-R0.1-SNAPSHOT")
    compileOnly("com.github.MilkBowl:VaultAPI:1.7.1") {
        exclude(group = "org.bukkit", module = "bukkit")
        exclude(group = "org.spigotmc", module = "spigot-api")
    }
    compileOnly("net.luckperms:api:5.5")
    compileOnly("org.apache.logging.log4j:log4j-core:2.24.1")
    compileOnly("com.google.code.gson:gson:2.11.0")

    // Embedded lightweight Netty HTTP + WebSocket server (shaded & relocated to avoid Paper Netty conflicts)
    implementation("io.netty:netty-codec-http:4.1.119.Final")
}

tasks {
    withType<JavaCompile>().configureEach {
        options.encoding = "UTF-8"
        options.release.set(21)
    }

    processResources {
        val props = mapOf("version" to project.version.toString())
        inputs.properties(props)
        filteringCharset = "UTF-8"
        filesMatching("plugin.yml") {
            expand(props)
        }
    }

    shadowJar {
        archiveBaseName.set("LianJieBridge")
        archiveClassifier.set("")
        archiveVersion.set(project.version.toString())

        relocate("io.netty", "com.lianjie.bridge.libs.netty")

        exclude("META-INF/*.SF")
        exclude("META-INF/*.DSA")
        exclude("META-INF/*.RSA")
        exclude("META-INF/maven/**")
    }

    build {
        dependsOn(shadowJar)
    }
}
