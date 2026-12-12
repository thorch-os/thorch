// SPDX-License-Identifier: GPL-2.0-or-later
#include "magneticmouseplugin.h"

#include <plugin.h>

class ThorchMagneticMouseFactory : public KWin::PluginFactory
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID PluginFactory_iid FILE "metadata.json")
    Q_INTERFACES(KWin::PluginFactory)

public:
    explicit ThorchMagneticMouseFactory() = default;

    std::unique_ptr<KWin::Plugin> create() const override
    {
        return std::make_unique<Thorch::MagneticMousePlugin>();
    }
};

#include "main.moc"
