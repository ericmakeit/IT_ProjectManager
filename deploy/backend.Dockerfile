# 构建上下文为仓库根目录：docker compose -f deploy/docker-compose.yml build backend
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /workspace
COPY backend/pom.xml backend/pom.xml
COPY backend/src backend/src
RUN --mount=type=cache,id=itpm-maven17,target=/root/.m2/repository,sharing=locked \
    mvn -B -ntp -f backend/pom.xml -DskipTests package \
    && jar tf backend/target/itpm.jar | grep -q 'BOOT-INF/classes/db/migration/V1__baseline.sql'

# eclipse-temurin:17-jre 官方镜像已内置 curl 与 ca-certificates，无需 apt 安装
FROM eclipse-temurin:17-jre
ENV TZ=Asia/Shanghai \
    JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=70.0"
WORKDIR /app
COPY --from=build /workspace/backend/target/itpm.jar /app/itpm.jar
RUN mkdir -p /app/files /app/backups
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/itpm.jar"]
