# For development: running the specs and releasing the gem
FROM ruby:3.4.13

ARG USERNAME=devuser
ARG USER_ID=1000
ARG GROUP_ID=1000

ENV LANG=C.UTF-8
ENV TZ=Asia/Tokyo

# Use the same UID/GID as the host user so that created files are not owned by root
RUN groupadd -g $GROUP_ID $USERNAME && \
  useradd -m -u $USER_ID -g $GROUP_ID -s /bin/bash $USERNAME && \
  mkdir -p /app && \
  chown -R $USERNAME:$USERNAME /app /usr/local/bundle

WORKDIR /app
USER $USERNAME

CMD ["/bin/bash"]
