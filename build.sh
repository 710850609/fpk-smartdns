BUILD_VERSION=7
SMARTDNS_LATEST_VERSION="unknown"
SMARTDNS_DOWNLOAD_URL="unknown"
DOWNLOAD_FILE="unknown"
SMARTDNS_VERSION="unknown"
BIN_DIR="smartdns/app/bin"
fnpack_url="https://static2.fnnas.com/fnpack/fnpack-1.3.4-linux-amd64"

declare -A PARAMS
# 默认值
PARAMS[build_all]="false"
PARAMS[build_pre]="true"
PARAMS[download_proxy]="true"
PARAMS[arch]="x86"
# 解析 key=value 格式的参数
for arg in "$@"; do
  if [[ "$arg" == *=* ]]; then
    key="${arg%%=*}"
    value="${arg#*=}"
    PARAMS["$key"]="$value"
  else
    # 处理标志参数
    case "$arg" in
      --pre)
        PARAMS[pre]="true"
        ;;
      *)
        echo "忽略未知参数: $arg"
        ;;
    esac
  fi
done

build_all="${PARAMS[build_all]}"
build_pre="${PARAMS[build_pre]}"
download_proxy="${PARAMS[download_proxy]}"
arch="${PARAMS[arch]}"
echo "build_all: ${build_all}"
echo "build_pre: ${build_pre}"
echo "download_proxy: ${download_proxy}"
echo "arch: ${arch}"


# platform 取值 x86, arm, risc-v, all
platform=""
os_min_version="1.0.0"
if [ "${arch}" == "x86" ]; then
    platform="x86"
    os_min_version="1.1.8"
elif [ "${arch}" == "arm" ]; then
    platform="arm"
    os_min_version="1.0.2"
# elif [ "${arch}" == "linux-riscv64" ]; then
#     platform="risc-v"
#     echo "脚本不支持riscv64"
#     exit 1
else
    echo "不支持的 arch 参数"
    exit 1
fi
echo "设置 platform 为: ${platform}"
echo "---------------------------------------"

get_smartdns_latest_version() {
    local arch_type=$1
    local latest_release=$(curl -s https://api.github.com/repos/pymumu/smartdns/releases/latest)
    if [ -z "$latest_release" ]; then
        echo "获取最新smartdns版本信息失败"
        exit 1
    fi
    # 提取版本号
    local version=$(echo "$latest_release" | jq -r .tag_name | sed 's/^Release//')
    # 提取对应架构的下载地址
    download_url=$(echo "$latest_release" | grep -oP '"browser_download_url": "\K(.*'"$arch_type"'-linux-all\.tar\.gz)"' | sed 's/["]//g')
    # https://github.com/pymumu/smartdns/releases/download/Release47.1/smartdns.1.2025.11.09-1443.x86_64-linux-all.tar.gz
    # https://github.com/pymumu/smartdns/releases/download/Release47.1/smartdns.1.2025.11.09-1443.aarch64-linux-all.tar.gz
    # 检查是否成功获取下载地址
    if [ -z "$download_url" ]; then
        echo "下载smartdns失败"
        exit 1
    fi
    # 将版本号和下载链接存储在全局变量中
    SMARTDNS_LATEST_VERSION="$version"
    SMARTDNS_DOWNLOAD_URL="$download_url"
    echo "smartdns最新版本: $SMARTDNS_LATEST_VERSION"
    echo "smartdns最新版本下载地址: $SMARTDNS_DOWNLOAD_URL"
}

get_smartdns_version() {
    if [ "${arch}" != "$(uname -m)" ]; then
        echo "非当前系统架构，跳过获取已安装smartdns版本"
        SMARTDNS_VERSION=$SMARTDNS_LATEST_VERSION
        return 0
    fi
    local bin_dir=$BIN_DIR
    if [ -f "${bin_dir}/run-smartdns" ]; then
        local version_output=$("${bin_dir}/run-smartdns" -v 2>&1)
        local version=$(echo "$version_output" | grep -oP 'Release\K(\d+\.\d+)')
        if [ -n "$version" ]; then
            echo "当前smartdns版本: $version"
            SMARTDNS_VERSION="$version"
        else
            echo "无法获取当前smartdns版本"
            exit 1
        fi
    else
        echo "smartdns二进制文件不存在，无法获取版本"
        exit 1
    fi
}

download_smartdns() {
    DOWNLOAD_FILE="smartdns-${arch}.tar.gz"
    # 非当前系统，强制下载最新版本，避免后续版本判断错误
    if [ "${build_all}" == "true" ] || [ ! -f "${DOWNLOAD_FILE}" ]; then
        local proxy_url="https://ghfast.top"
        if [ "$download_proxy" == "true" ]; then
            SMARTDNS_DOWNLOAD_URL=${proxy_url}/${SMARTDNS_DOWNLOAD_URL}
        fi
        echo "开始下载: ${SMARTDNS_DOWNLOAD_URL}"
        rm -f "${DOWNLOAD_FILE}"
        wget -O "${DOWNLOAD_FILE}" "${SMARTDNS_DOWNLOAD_URL}"
        if [ ! -f "${DOWNLOAD_FILE}" ]; then
            echo "下载smartdns失败"
            exit 1
        fi
    fi
}

update_app() {
    local bin_dir=$BIN_DIR
    local temp_dir="temp"
    bash -c "rm -rf ${bin_dir}" 2>&1
    bash -c "mkdir -p ${bin_dir}" 2>&1
    bash -c "mkdir -p ${temp_dir}" 2>&1
    echo "开始解压 ${DOWNLOAD_FILE}"
    bash -c "tar -xzf ${DOWNLOAD_FILE} -C ${temp_dir}" 2>&1
    echo "开始复制应用文件"
    bash -c "cp -rf ${temp_dir}/smartdns/usr/local/lib/smartdns/* ${bin_dir}" 2>&1
    bash -c "cp -rf ${temp_dir}/smartdns/etc/smartdns/smartdns.conf ${bin_dir}" 2>&1
    # 遇到有需要指定UI插件和UI前端
    bash -c "mv -f ${temp_dir}/smartdns/usr/share/smartdns/wwwroot ${bin_dir}" 2>&1
    bash -c "rm -rf ${temp_dir}" 2>&1
    echo "更新应用文件完成"
    get_smartdns_version
    jq ".[0].items |= map(if .field == \"smartdns_version\" then .initValue = \"$SMARTDNS_VERSION\" else . end)" smartdns/wizard/config > temp.json \
    && mv temp.json smartdns/wizard/config || echo "更新 wizard config 失败"
    echo "更新配置向导中的SmartDNS版本号为: ${SMARTDNS_VERSION}"
    echo "---------------------------------------"
    # 飞牛安装报错： chown /vol1/@appcenter/smartdns/bin/lib/ld-linux.so: too many levels of symbolic links
    # 改用压缩，安装时再解压
    tar -czf "smartdns/app/bin.tar.gz" -C "${bin_dir}" .
    rm -rf "${bin_dir}"
    echo "压缩为bin.tar.gz完成"
}


build_fpk() {
    # get_smartdns_version
    local fpk_version="${SMARTDNS_VERSION}.${BUILD_VERSION}"
    if [ "$build_pre" == 'true' ];then 
#        cur_time=$(date +"%Y%m%d_%H%M%S")
        # 追加修订号 r：分钟级时间戳取后 6 位（实测 999999 可过、8 位报错，保守限制在 6 位内）
        cur_time="-$(( $(date +%s) / 60 % 1000000 ))"
        echo "当前时间：$cur_time"
        fpk_version="${fpk_version}${cur_time}"
    fi
    sed -i "s|^[[:space:]]*version[[:space:]]*=.*|version=${fpk_version}|" 'smartdns/manifest'
    echo "设置 manifest 的 version 为: ${fpk_version}"
    sed -i "s|^[[:space:]]*platform[[:space:]]*=.*|platform=${platform}|" 'smartdns/manifest'
    echo "设置 manifest 的 platform 为: ${platform}"
    sed -i "s|^[[:space:]]*os_min_version[[:space:]]*=.*|os_min_version=${os_min_version}|" 'smartdns/manifest'
    echo "设置 manifest 的 os_min_version 为: ${os_min_version}"

    echo "开始打包 fpk"
    # 检查签名证书与密钥文件是否存在，缺失则中止
    if [ ! -f "./developer.key" ] || [ ! -f "./developer.crt" ]; then
        echo "错误：缺少签名文件 ./developer.key 或 ./developer.crt"
        exit 1
    fi

    # 当前目录没有 fnpack 可执行文件时，下载并重命名为 fnpack
    if [ ! -x "./fnpack" ]; then
        echo "未找到本地 fnpack，开始下载: ${fnpack_url}"
        wget -O "fnpack" "${fnpack_url}"
        if [ ! -f "./fnpack" ]; then
            echo "下载 fnpack 失败"
            exit 1
        fi
        chmod +x "./fnpack"
    fi

    # 导入签名证书
    ./fnpack cert import -key ./developer.key -crt ./developer.crt || { echo "导入签名证书失败"; exit 1; }

    # 打包生成 smartdns.fpk
    ./fnpack build --directory smartdns/ || { echo "打包失败"; exit 1; }

    fpk_name="smartdns-${fpk_version}-${platform}.fpk"
    rm -f "${fpk_name}"
    mv smartdns.fpk "${fpk_name}"
    echo "打包完成: ${fpk_name}"
}


get_smartdns_latest_version $arch
download_smartdns
update_app
build_fpk

exit 0