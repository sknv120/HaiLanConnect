plugins {
    java
    id("com.gradleup.shadow") version "8.3.6"
}

group = "com.hailan"
val rootVersionFile = rootProject.projectDir.resolve("../VERSION")
version = if (rootVersionFile.exists()) rootVersionFile.readText().trim() else "2.0.0"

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

    // Embedded lightweight Netty HTTP + WebSocket + TLS server (shaded & relocated to avoid Paper Netty conflicts)
    implementation("io.netty:netty-codec-http:4.1.119.Final")
    implementation("io.netty:netty-handler:4.1.119.Final")

    // Unit & integration test suite
    testImplementation("io.papermc.paper:paper-api:1.21.4-R0.1-SNAPSHOT")
    testImplementation("com.github.MilkBowl:VaultAPI:1.7.1") {
        exclude(group = "org.bukkit", module = "bukkit")
        exclude(group = "org.spigotmc", module = "spigot-api")
    }
    testImplementation("net.luckperms:api:5.5")
    testImplementation("org.apache.logging.log4j:log4j-core:2.24.1")
    testImplementation("com.google.code.gson:gson:2.11.0")
    testImplementation("org.junit.jupiter:junit-jupiter:5.11.4")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
    testImplementation("org.mockito:mockito-core:5.14.2")
}

tasks {
    withType<JavaCompile>().configureEach {
        options.encoding = "UTF-8"
        options.release.set(21)
    }

    test {
        useJUnitPlatform()
        jvmArgs("-XX:+EnableDynamicAgentLoading")
        testLogging {
            events("passed", "skipped", "failed")
            showStandardStreams = false
        }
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
        archiveBaseName.set("HaiLanConnect")
        archiveClassifier.set("")
        archiveVersion.set(project.version.toString())

        relocate("io.netty", "com.hailan.connect.libs.netty")

        exclude("META-INF/*.SF")
        exclude("META-INF/*.DSA")
        exclude("META-INF/*.RSA")
        exclude("META-INF/maven/**")
    }

    build {
        dependsOn(test, shadowJar)
    }
}
