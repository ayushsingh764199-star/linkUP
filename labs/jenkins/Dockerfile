FROM jenkins/jenkins:lts-jdk21
USER root
# The docker command only. The engine runs in the other container.
COPY --from=docker:cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker:cli /usr/local/libexec/docker/cli-plugins/docker-buildx /usr/local/libexec/docker/cli-plugins/docker-buildx
USER jenkins
RUN jenkins-plugin-cli --plugins \
    workflow-aggregator git github-branch-source docker-workflow \
    credentials-binding junit timestamper pipeline-graph-view
