FROM ubuntu:noble AS base

LABEL maintainer="jtogni78"

# Get the container up to date
RUN apt-get -yq update && apt-get -yq dist-upgrade
RUN apt-get -yq install curl wget unzip procps vim iputils-ping

# Install X11
RUN apt-get -yq install xserver-xorg-video-dummy # upgrading to xorg (previously used xvfb)
COPY dstrader/etc/xorg.conf /etc/X11/xorg.conf.d/

# Install Java
RUN apt-get -yq install openjdk-21-jre-headless
RUN apt-get -yq install openjfx

# age + sops for SOPS-encrypted secrets (replaces the committed-GPG-key scheme).
# The host's age key is bind-mounted at runtime; only public keys are in the repo.
RUN apt-get -yq install age ca-certificates \
 && ARCH=$(dpkg --print-architecture) \
 && SOPS_TAG=$(curl -fsSL https://api.github.com/repos/getsops/sops/releases/latest | grep -oP '"tag_name": "\K[^"]+') \
 && curl -fsSL -o /usr/local/bin/sops "https://github.com/getsops/sops/releases/download/${SOPS_TAG}/sops-${SOPS_TAG}.linux.${ARCH}" \
 && chmod 0755 /usr/local/bin/sops


### Python auto login & TWS
FROM base AS ibc

RUN apt-get -qy install python3-pip python3-tk python3-dev gnome-screenshot dbus-x11
RUN python3 -m pip config set global.break-system-packages true
RUN pip3 -q install pyautogui ConfigParser pillow
RUN pip3 freeze > requirements.txt

ARG version=latest
ARG arch=x64
ARG tws_url=https://download2.interactivebrokers.com/installers/tws

RUN cd /tmp \
    && curl -s -O ${tws_url}/${version}/tws-${version}-linux-${arch}.sh \
    && chmod +x tws-${version}-linux-${arch}.sh \
    && cd \
    && /tmp/tws-${version}-linux-${arch}.sh -q \
    && rm /tmp/tws-${version}-linux-${arch}.sh


### VNC Server
FROM ibc AS ibc_vnc

RUN apt-get -yq update
RUN apt-get -yq install x11vnc mysql-client
RUN mkdir /var/log/dstrader

WORKDIR /root/dstrader

CMD /root/dstrader/run.sh