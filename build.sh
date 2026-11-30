#!/usr/bin/env sh
set -e

echo "BUILDING OMEKA"
git config --global --add safe.directory /build
git submodule init
git submodule update --init --recursive --force

if [ -n "${OMEKA_VERSION:-}" ]; then
  echo "CHECKOUT OMEKA ${OMEKA_VERSION}"
  git -C ./omeka-s fetch --force --tags
  if git -C ./omeka-s rev-parse --verify --quiet "refs/tags/${OMEKA_VERSION}" >/dev/null; then
    git -C ./omeka-s checkout "${OMEKA_VERSION}"
  elif git -C ./omeka-s rev-parse --verify --quiet "refs/tags/v${OMEKA_VERSION}" >/dev/null; then
    git -C ./omeka-s checkout "v${OMEKA_VERSION}"
  elif git -C ./omeka-s rev-parse --verify --quiet "refs/remotes/origin/${OMEKA_VERSION}" >/dev/null; then
    git -C ./omeka-s checkout "${OMEKA_VERSION}"
  else
    echo "Unable to resolve OMEKA_VERSION=${OMEKA_VERSION} in ./omeka-s" >&2
    exit 1
  fi
fi

cd ./omeka-s
echo "APPLY OMEKA SECURITY PATCHES"
# TEMPORARY SECURITY WORKAROUND: Omeka 4.2.1 locks Mirador to 4.0.0, which
# permits the vulnerable i18next versions below 26.3.4. Mirador 4.2.6 supports
# the patched i18next release. Remove this override once Omeka ships an update
# with a patched Mirador dependency and package-lock.json.
npm install mirador@4.2.6 --save-exact --package-lock-only --ignore-scripts --no-audit
npm audit fix --omit dev --audit-level=moderate
echo "INSTALL OMEKA PHP DEPENDENCIES"
php -r "copy('https://getcomposer.org/installer', 'composer-setup.php');"
php composer-setup.php --install-dir=/usr/local/bin --filename=composer
rm composer-setup.php
COMPOSER_ALLOW_SUPERUSER=1 COMPOSER_HOME=/tmp composer install --no-dev --prefer-dist --no-interaction --optimize-autoloader --classmap-authoritative
npm install
npm install ckeditor4@4.25.0
npx gulp init

# TODO look into why omeka-s devs install ckeditor twice in two different fashions.
rm -fR ./application/asset/vendor/ckeditor
cp -fR ./node_modules/ckeditor4 ./application/asset/vendor/ckeditor


echo "UNINSTALL ALL OMEKA DEV DEPENDENCIES"
npm uninstall $(jq -r '.devDependencies | keys | join(" ")' < package.json) --save-dev
cd -

rm -rf /var/www/html/
mv ./omeka-s/ /var/www/html/
# The Composer lockfile includes development-only packages that are excluded
# above, including symfony/filesystem. Do not ship that unused dependency
# metadata in the runtime image. Remove this once Omeka ships a lockfile with
# a patched Symfony dependency.
rm -f /var/www/html/composer.lock

cp -f -p files/omeka/application/src/Form/LoginForm.php /var/www/html/application/src/Form/
cp -f -p files/omeka/application/config/application.config.php /var/www/html/application/config/
cp -f -p files/omeka/application/view/omeka/index/index.phtml /var/www/html/application/view/omeka/index/

mkdir -p /var/www/html/config/
mkdir -p /var/www/html/files/
mkdir -p /var/www/html/modules/
mkdir -p /var/www/html/themes/
mkdir -p /var/log/
mkdir -p /etc/ImageMagick-6/

chown -R nobody:nobody /var/log/apache2/

cp imagemagick-policy.xml /etc/ImageMagick-6/policy.xml
cp .htaccess /var/www/html/.htaccess
cp database.ini /var/www/html/config/
cp local.config.php /var/www/html/config/
cp -pr files/apache2/httpd.conf /etc/apache2

echo "ServerName localhost" >> /etc/apache2/httpd.conf

echo "INSTALLING OMEKA MODULES"
for dir in $(ls ./modules); do
  mv ./modules/$dir /var/www/html/modules/$dir
done


echo "INSTALLING OMEKA THEMES"
for dir in $(ls ./themes); do
  mv ./themes/$dir /var/www/html/themes/$dir
done

echo "CLEANING UP"
chown -R nobody:nobody /var/www/html/
chown -R nobody:nobody /run/apache2/
chmod 600 /var/www/html/config/database.ini
chmod 600 /var/www/html/config/local.config.php
chmod 600 /var/www/html/.htaccess

rm -rf /build
apk del build-dependencies
