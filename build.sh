#!/bin/bash

MVN_OPTS="-Duser.home=/var/maven -T 4"

if [ ! -e node_modules ]
then
  mkdir node_modules
fi

case `uname -s` in
  MINGW*)
    USER_UID=1000
    GROUP_UID=1000
    ;;
  *)
    if [ -z ${USER_UID:+x} ]
    then
      USER_UID=`id -u`
      GROUP_GID=`id -g`
    fi
esac

# If DEBUG env var is set to "true" then set -x to enable debug mode
if [ "$DEBUG" == "true" ]; then
	set -x
	EDIFICE_CLI_DEBUG_OPTION="--debug"
else
	EDIFICE_CLI_DEBUG_OPTION=""
fi

init() {
  me=`id -u`:`id -g`
  echo "DEFAULT_DOCKER_USER=$me" > .env

  # If CLI_VERSION is empty set to latest
  if [ -z "$CLI_VERSION" ]; then
    CLI_VERSION="latest"
  fi
  # Create a build.compose.yaml file from following template
  cat <<EOF > build.compose.yaml
services:
  edifice-cli:
    image: opendigitaleducation/edifice-cli:$CLI_VERSION
    user: "$DEFAULT_DOCKER_USER"
EOF
  # Copy /root/edifice from edifice-cli container to host machine
  docker compose -f build.compose.yaml create edifice-cli
  docker compose -f build.compose.yaml cp edifice-cli:/root/edifice ./edifice
  docker compose -f build.compose.yaml rm -fsv edifice-cli
  rm -f build.compose.yaml
  chmod +x edifice
  ./edifice version $EDIFICE_CLI_DEBUG_OPTION
}

clean () {
  docker compose run --rm maven mvn $MVN_OPTS clean
}

install () {
   docker compose run --rm maven mvn $MVN_OPTS install -DskipTests
 }

 test () {
   docker compose run --rm maven mvn $MVN_OPTS test
 }

# Under node >= 12, gulp 3 exits 0 without running 'build' when webpack reports an error:
# start from a clean view/ and fail if it was not generated.
# package-lock.json is removed too: npm 8 writes it (git ignores it) and, in a reused
# workspace, the next install would follow it and pin the dist-tag dependencies.
buildNode () {
  #jenkins
  echo "[buildNode] Get branch name from jenkins env..."
  BRANCH_NAME=`echo $GIT_BRANCH | sed -e "s|origin/||g"`
  if [ "$BRANCH_NAME" = "" ]; then
    echo "[buildNode] Get branch name from git..."
    BRANCH_NAME=`git branch | sed -n -e "s/^\* \(.*\)/\1/p"`
  fi
  if [ "$BRANCH_NAME" = "" ]; then
    echo "[buildNode] Branch name should not be empty!"
    exit -1
  fi

  if [ "$BRANCH_NAME" = 'master' ]; then
      echo "[buildNode] Use entcore version from package.json ($BRANCH_NAME)"
      case `uname -s` in
        MINGW*)
          docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install --no-bin-links && npm update entcore && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
          ;;
        *)
          docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install && npm update entcore && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
      esac
  else
      echo "[buildNode] Use entcore tag $BRANCH_NAME"
      entcore_tags=$(npm dist-tags ls @edifice.io/infra-front)
      if [[ $entcore_tags == *"$BRANCH_NAME"* ]]; then
        case `uname -s` in
          MINGW*)
            docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install --no-bin-links && npm rm --no-save entcore && npm install --no-save entcore@npm:@edifice.io/infra-front@$BRANCH_NAME && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
                        ;;
          *)
            docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install && npm rm --no-save entcore && npm install --no-save entcore@npm:@edifice.io/infra-front@$BRANCH_NAME && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
        esac
      else
        case `uname -s` in
           MINGW*)
             docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install --no-bin-links && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
                ;;
           *)
             docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "rm -rf src/main/resources/view package-lock.json && npm install && node_modules/gulp/bin/gulp.js build && test -d src/main/resources/view"
        esac
      fi
  fi
}

testNode () {
  rm -rf coverage
  rm -rf */build
  case `uname -s` in
    MINGW*)
      docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "npm install --no-bin-links && node_modules/gulp/bin/gulp.js drop-cache &&  npm test"
      ;;
    *)
      docker compose run --rm -u "$USER_UID:$GROUP_GID" node sh -c "npm install && node_modules/gulp/bin/gulp.js drop-cache && npm test"
  esac
}

publish() {
  version=`docker compose run --rm maven mvn $MVN_OPTS help:evaluate -Dexpression=project.version -q -DforceStdout`
  level=`echo $version | cut -d'-' -f3`
  case "$level" in
    *SNAPSHOT) export nexusRepository='snapshots' ;;
    *)         export nexusRepository='releases' ;;
  esac

  docker compose run --rm  maven mvn -DrepositoryId=ode-$nexusRepository -DskipTests --settings /var/maven/.m2/settings.xml deploy
}

publishNexus() {
  version=`docker compose run --rm maven mvn $MVN_OPTS help:evaluate -Dexpression=project.version -q -DforceStdout`
  level=`echo $version | cut -d'-' -f3`
  case "$level" in
    *SNAPSHOT) export nexusRepository='snapshots' ;;
    *)         export nexusRepository='releases' ;;
  esac
  docker compose run --rm  maven mvn $MVN_OPTS -DrepositoryId=ode-$nexusRepository -Durl=$repo -DskipTests -Dmaven.test.skip=true --settings /var/maven/.m2/settings.xml deploy
}

if [ ! -e .env ]; then
  init
fi

for param in "$@"
do
  case $param in
    init)
      init
      ;;
    clean)
      clean
      ;;
    buildNode)
      buildNode
      ;;
    install)
      buildNode && install
      ;;
    publish)
      publish
      ;;
    publishNexus)
      publishNexus
      ;;
    test)
      test
      ;;
    testNode)
      testNode
      ;;
    *)
      echo "Invalid argument : $param"
  esac
  if [ ! $? -eq 0 ]; then
    exit 1
  fi
done

